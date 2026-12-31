open Wasm_link

module Cmi_format = Melange_compiler_libs.Cmi_format
module Config = Melange_compiler_libs.Config
module Types = Melange_compiler_libs.Types

let fail label = raise (Failure label)
let check label condition = if not condition then fail label

let contains text fragment =
  let text_length = String.length text and fragment_length = String.length fragment in
  let rec loop offset =
    offset + fragment_length <= text_length
    && (String.sub text offset fragment_length = fragment || loop (offset + 1))
  in
  fragment_length = 0 || loop 0

let expect_error label fragment action =
  match action () with
  | exception Cmi_check.Error error ->
      let message = Cmi_check.error_to_string error in
      check (label ^ ": " ^ message) (contains message fragment)
  | exception exn -> fail (label ^ ": unexpected " ^ Printexc.to_string exn)
  | _ -> fail (label ^ ": bad CMI/CMW binding was accepted")

let drop_cmi_suffix path = Filename.chop_suffix path ".cmi"

let arity expression =
  let rec loop count expression = match Types.get_desc expression with
    | Types.Tarrow (Asttypes.Nolabel, _, result, _) -> loop (count + 1) result
    | _ -> count
  in
  loop 0 expression

let info_of_cmi path =
  let cmi = Cmi_format.read_cmi path in
  let names = List.filter_map (fun item -> match item with
    | Types.Sig_value (id, _, _) | Types.Sig_module (id, _, _, _, _) | Types.Sig_typext (id, _, _, _) ->
        Some (Ident.name id)
    | _ -> None) cmi.cmi_sign
  in
  let exports = List.mapi (fun ordinal source_name -> { Unit_info.source_name; ordinal; value_kind = `Eqref }) names in
  let type_identities = List.map (fun (export : Unit_info.export) ->
    { Unit_info.scope = cmi.cmi_name;
      identity = Printf.sprintf "%s/%d" export.source_name export.ordinal;
      representation = "eqref-or-closure" }) exports
  in
  let signatures = List.filter_map (fun item -> match item with
    | Types.Sig_value (id, description, _) ->
        let count = arity description.val_type in
        if count = 0 then None
        else Some { Unit_info.owner = cmi.cmi_name; export_name = Ident.name id;
          parameters = List.init count (fun _ -> "eqref"); results = [ "eqref" ];
          convention = "CMW.call.ml-closure.v1:16-eqref-arguments,closure-block,exact-runtime-arity" }
    | _ -> None) cmi.cmi_sign
  in
  let cmi_all_cmi_crcs = List.map (fun (name, digest) ->
    { Unit_info.unit_name = name; digest = Option.map Digest.to_hex digest }) cmi.cmi_crcs
  in
  let cmi_digest = match cmi_all_cmi_crcs with
    | { unit_name; digest = Some digest; _ } :: _ when unit_name = cmi.cmi_name -> Unit_info.Known digest
    | _ -> Unit_info.Unknown "missing own digest"
  in
  { Unit_info.format = Unit_info.current_format; version = Unit_info.current_version;
    report_abi = "CMW.report-abi.v1"; compiler_syntax = Config.version;
    compiler_revision = Known Git_commit.version; module_name = cmi.cmi_name;
    cmi_digest; cmi_path = Known path;
    cmi_sign = Known (Format.asprintf "%a" Melange_compiler_libs.Printtyp.signature cmi.cmi_sign);
    cmi_all_cmi_crcs; source_filename = Known (drop_cmi_suffix path ^ ".ml");
    output_prefix = Known (drop_cmi_suffix path);
    main_module_block_size = List.length exports; required_globals = []; exports;
    type_identities; signatures; tags = [];
    canonical_root = cmi.cmi_name ^ "!";
    root_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor";
    registration_table = [ { Unit_info.import_module = cmi.cmi_name; import_name = cmi.cmi_name;
      export_name = "unit_root"; function_name = "register_" ^ cmi.cmi_name; arity = 1 } ];
    initialization_export = "initialize"; main_export = "main"; root_global_export = "unit_root";
    integer_representation = "signed-i31; arithmetic follows bounded i31 wrapping; larger OCaml integer constants rejected";
    unknowns = [] }

let () =
  if Array.length Sys.argv <> 4 then fail "expected shared, main and alias CMIs";
  let verify_bounded label info =
    try Cmi_check.verify info with
    | Cmi_check.Error error -> fail (label ^ ": " ^ Cmi_check.error_to_string error)
  in
  let shared = info_of_cmi Sys.argv.(1) in
  let main = info_of_cmi Sys.argv.(2) in
  let alias = info_of_cmi Sys.argv.(3) in
  let shared_checked = verify_bounded "shared" shared in
  let main_checked = verify_bounded "main" main in
  let alias_checked = verify_bounded "alias" alias in
  check "shared module name" (shared_checked.module_name = "Z_cmi_shared");
  check "main module name" (main_checked.module_name = "A_cmi_main");
  check "main arity retained" (match Cmi_check.find_value main_checked "add_via_closure" with
    | Some { arity = Some 2; _ } -> true | _ -> false);
  check "dense OCaml tuple retained" (match Cmi_check.find_value shared_checked "dense" with
    | Some { language_type; _ } -> contains language_type "tuple(" && contains language_type "predef:int"
    | None -> false);
  check "CMI path identity is canonical hexadecimal ASCII"
    (match Cmi_check.find_value shared_checked "shared", shared.cmi_digest with
     | Some { language_type; _ }, Known digest ->
         contains language_type ("cmi:Z_cmi_shared.box@" ^ digest ^ ")")
         && String.for_all (fun character -> Char.code character < 128) language_type
     | _ -> false);
  check "predefined int distinguished from ref box" (match Cmi_check.find_value shared_checked "shared" with
    | Some { language_type; _ } -> contains language_type "cmi:Z_cmi_shared.box@" && not (contains language_type "predef:int")
    | None -> false);
  check "module structure retained without inventing alias identity" (match Cmi_check.find_value alias_checked "Main" with
    | Some { language_type; _ } ->
        contains language_type "module-structure:cmi:M_cmi_alias.Main@" && contains language_type "alias-relationship=unknown"
    | None -> false);
  check "bounded closure status is machine-readable and incomplete"
    (shared_checked.local_cmi_checked && not shared_checked.transitive_type_closure_checked
     && contains shared_checked.type_closure_unknown "external transitive signatures");
  expect_error "wrong compiler, unchanged CMI digest" "compiler syntax mismatch"
    (fun () -> Cmi_check.verify { main with compiler_syntax = "wrong-compiler" });
  expect_error "unknown compiler revision" "revision unavailable"
    (fun () -> Cmi_check.verify { main with compiler_revision = Unknown "unknown source revision" });
  expect_error "wrong compiler revision" "incompatible compiler revisions"
    (fun () -> Cmi_check.verify { main with compiler_revision = Known (String.make 40 '0') });
  expect_error "wrong own digest" "own CMI digest differs"
    (fun () -> Cmi_check.verify { main with cmi_digest = Known (String.make 32 '0') });
  expect_error "wrong signature rendering" "cmi_sign differs"
    (fun () -> Cmi_check.verify { main with cmi_sign = Known "val add_via_closure : int" });
  expect_error "wrong CRC closure" "cmi_all_cmi_crcs differs"
    (fun () -> Cmi_check.verify { main with cmi_all_cmi_crcs = List.rev main.cmi_all_cmi_crcs });
  expect_error "wrong module identity" "CMI module mismatch"
    (fun () -> Cmi_check.verify { main with module_name = "Wrong_unit" });
  expect_error "wrong closure parameter relation" "parameter relation differs"
    (fun () ->
      let signatures = List.map (fun (signature : Unit_info.signature) ->
        if signature.export_name = "add_via_closure" then { signature with parameters = [ "eqref" ] } else signature)
        main.signatures
      in
      Cmi_check.verify { main with signatures });
  expect_error "missing closure signature" "lacks a typed signature"
    (fun () ->
      let signatures = List.filter (fun (signature : Unit_info.signature) -> signature.export_name <> "add_via_closure") main.signatures in
      Cmi_check.verify { main with signatures });
  expect_error "missing type identity" "ordered type identity"
    (fun () -> Cmi_check.verify { main with type_identities = [] });
  let extra : Unit_info.export = { source_name = "invented"; ordinal = List.length main.exports; value_kind = `Eqref } in
  expect_error "invented source export" "no actual CMI value"
    (fun () -> Cmi_check.verify { main with exports = main.exports @ [ extra ] });
  Printf.printf "PASS real melc CMI verification (%d/%d/%d exports; compiler/digest/sign/CRC/arity negatives)\n"
    (List.length shared.exports) (List.length main.exports) (List.length alias.exports)

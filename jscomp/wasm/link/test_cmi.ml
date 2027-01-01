open Wasm_link

module Cmi_format = Melange_compiler_libs.Cmi_format
module Config = Melange_compiler_libs.Config
module Types = Melange_compiler_libs.Types
module Cmi_type = Melange_wasm_lowering.Cmi_type
module Predef = Melange_compiler_libs.Predef
module Shape = Wasm_shape.Shape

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

let canonical_type cmi label expression =
  try Cmi_type.canonical cmi expression with
  | Cmi_type.Error message -> fail (label ^ ": " ^ message)

let info_of_cmi path =
  let cmi = Cmi_format.read_cmi path in
  let own_digest = match List.assoc_opt cmi.cmi_name cmi.cmi_crcs with
    | Some (Some digest) -> Digest.to_hex digest
    | _ -> fail ("missing own CMI identity for " ^ path)
  in
  let dependency_crc unit_name = match List.assoc_opt unit_name cmi.cmi_crcs with
    | Some (Some digest) -> Digest.to_hex digest
    | _ -> fail ("missing dependency CMI identity for " ^ unit_name)
  in
  let records = Wasm_shape.Cmi_provenance.records_of_cmi cmi in
  let rec checked_shape expression : Shape.t =
    match Types.get_desc expression with
    | Types.Tarrow (Asttypes.Nolabel, parameter, result, _) ->
        Shape.Arrow (checked_shape parameter, checked_shape result)
    | Types.Tarrow _ -> fail (path ^ ": unsupported labelled arrow fixture")
    | Types.Ttuple elements -> Shape.Tuple (List.map (fun (_, item) -> checked_shape item) elements)
    | Types.Tconstr (constructor, [], _)
      when Path.same constructor Predef.path_int || Path.same constructor Predef.path_bool
           || Path.same constructor Predef.path_char || Path.same constructor Predef.path_exn
           || Path.same constructor Predef.path_string || Path.same constructor Predef.path_bytes
           || Path.same constructor Predef.path_unit -> Shape.Non_function
    | Types.Tconstr (constructor, [element], _) when Path.same constructor Predef.path_list ->
        Shape.List (checked_shape element)
    | Types.Tconstr (constructor, [element], _) when Path.same constructor Predef.path_array ->
        Shape.Array [checked_shape element]
    | Types.Tconstr (constructor, [element], _)
      when String.equal (Path.name constructor) "ref" || String.equal (Path.name constructor) "Stdlib.ref" ->
        Shape.Record ["contents", checked_shape element]
    | Types.Tconstr (constructor, arguments, _) ->
        (match List.assoc_opt (Path.name constructor) records with
        | Some ([], fields) when arguments = [] ->
            Shape.Record (List.map (fun (name, field) -> name, checked_shape field) fields)
        | Some _ | None -> Shape.Unknown)
    | Types.Tpoly (body, []) | Types.Tsubst (body, _) -> checked_shape body
    | Types.Tvar _ | Types.Texpand _ | Types.Tpoly _ | Types.Tunivar _ | Types.Tobject _
    | Types.Tfield _ | Types.Tnil | Types.Tvariant _ | Types.Tpackage _ | Types.Tfunctor _
    | Types.Tlink _ -> Shape.Unknown
  in
  let plain representation = representation, [], None in
  let expected_type name = match List.find_opt (fun item ->
    match item with
    | Types.Sig_value (id, _, _) | Types.Sig_module (id, _, _, _, _)
    | Types.Sig_typext (id, _, _, _) -> Ident.name id = name
    | _ -> false) cmi.cmi_sign with
    | Some (Types.Sig_value (_, description, _)) ->
        let expression = description.Types.val_type in
        let representation = canonical_type cmi (path ^ ":" ^ name) expression in
        (match Types.get_desc expression with
         | Types.Tarrow (Asttypes.Nolabel, _, _, _) ->
             let parameters, result =
               try Cmi_type.language cmi expression with
               | Cmi_type.Error message -> fail (path ^ ":" ^ name ^ ": " ^ message)
             in
             representation, parameters, Some result
         | _ -> plain representation)
    | Some (Types.Sig_typext (_, extension, _, _)) ->
        if extension.Types.ext_ret_type <> None then
          fail "unsupported GADT exception fixture";
        let arguments = match extension.ext_args with
          | Types.Cstr_tuple expressions ->
              List.map (canonical_type cmi (path ^ ":" ^ name)) expressions
          | Types.Cstr_record _ -> fail "unsupported record exception fixture"
        in
        plain (Printf.sprintf "exception:cmi:%s.%s@%s(%s)"
          cmi.cmi_name name own_digest (String.concat "," arguments))
    | Some (Types.Sig_module (_, _, { md_type = Types.Mty_alias path; _ }, _, _)) ->
        let digest = match path with
          | Path.Pident id -> dependency_crc (Ident.name id)
          | _ -> fail "unsupported nested module-alias fixture"
        in
        plain (Printf.sprintf "module-alias(cmi:%s@%s)" (Path.name path) digest)
    | Some (Types.Sig_module _) ->
        plain (Printf.sprintf "module-structure:cmi:%s.%s@%s;alias-relationship=unknown"
          cmi.cmi_name name own_digest)
    | Some _ | None -> fail ("no explicit expected CMI entry for " ^ name)
  in
  let names = List.filter_map (fun item -> match item with
    (* [Translmod.runtime_fields] contains no ML aliases, but does contain
       each structural module, ordinary value and extension constructor. *)
    | Types.Sig_module (_, _, { md_type = Types.Mty_alias _; _ }, _, _) -> None
    | Types.Sig_value (id, _, _) | Types.Sig_module (id, _, _, _, _) | Types.Sig_typext (id, _, _, _) ->
        Some (Ident.name id)
    | _ -> None) cmi.cmi_sign
  in
  let signatures = List.filter_map (fun name ->
    let representation, parameters, result = expected_type name in
    match result with
    | None -> None
    | Some language_result ->
        Some { Unit_info.owner = cmi.cmi_name; export_name = name;
          parameters = List.init (List.length parameters) (fun _ -> "eqref"); results = [ "eqref" ];
          convention = "CMW.call.ml-closure.v2:16-eqref-arguments,closure-block,exact-runtime-arity";
          language_parameters = parameters; language_result }
    | exception Invalid_argument _ -> fail ("invalid explicit arrow for " ^ name ^ ": " ^ representation)) names
  in
  let exports = List.mapi (fun ordinal source_name ->
    let _, _, result = expected_type source_name in
    { Unit_info.source_name; ordinal;
      value_kind = match result with None -> `Eqref | Some _ -> `Closure }) names in
  let type_identities = List.map (fun (export : Unit_info.export) ->
    let representation, _, _ = expected_type export.source_name in
    { Unit_info.scope = cmi.cmi_name;
      identity = Printf.sprintf "%s/%d" export.source_name export.ordinal;
      representation }) exports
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
    export_shapes = List.filter_map (fun item ->
      match item with
      | Types.Sig_value (id, description, _) ->
          Some { Unit_info.source_name = Ident.name id; shape = checked_shape description.Types.val_type;
                 stages = None; nested = None }
      | Types.Sig_module _ | Types.Sig_type _ | Types.Sig_modtype _ | Types.Sig_typext _
      | Types.Sig_class _ | Types.Sig_class_type _ -> None) cmi.cmi_sign;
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
    | Cmi_check.Error error ->
        fail (label ^ ": " ^ Cmi_check.error_to_string error)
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
  check "application result is explicit CMI arrow evidence" (match Cmi_check.find_value main_checked "add_via_closure" with
    | Some { language_shape = { parameters = [ "poly0(apply(predef:int,[]))"; "poly0(apply(predef:int,[]))" ];
          result = Some "apply(predef:int,[])"; structure = None; _ }; _ } -> true
    | _ -> false);
  check "partial application has only remaining CMI arrow" (match Cmi_check.find_value shared_checked "partial" with
    | Some { arity = Some 1; language_type = "arrow(poly0(apply(predef:int,[])),apply(predef:int,[]))"; _ } -> true | _ -> false);
  check "higher-order argument is canonical" (match Cmi_check.find_value shared_checked "higher_order" with
    | Some { language_shape = { parameters = [ "poly0(arrow(poly0(apply(predef:int,[])),apply(predef:int,[])))"; "poly0(apply(predef:int,[]))" ]; result = Some "apply(predef:int,[])"; _ }; _ } -> true
    | _ -> false);
  check "structured record keeps ordered typed fields" (match Cmi_check.find_value shared_checked "structured" with
    | Some { arity = None; language_shape = { structure = Some (Cmi_check.Record record); _ }; _ } ->
        record.constructor_name = "fn_box" &&
        (match record.fields with
         | [ callback; prefix ] ->
             callback.label = "callback" && callback.ordinal = 0 &&
             callback.field_type.parameters = [ "poly0(apply(predef:int,[]))" ] &&
             callback.field_type.result = Some "apply(predef:int,[])" && not callback.mutable_ &&
             prefix.label = "prefix" && prefix.ordinal = 1 &&
             prefix.field_type.representation = "apply(predef:string,[])" &&
             prefix.field_type.structure = None
         | _ -> false)
    | _ -> false);
  check "list contains a CMI-proven function, not an opaque block" (match Cmi_check.find_value shared_checked "list" with
    | Some { arity = None; language_shape = { structure = Some (Cmi_check.List element); _ }; _ } ->
        element.representation = "arrow(poly0(apply(predef:int,[])),apply(predef:int,[]))" && element.parameters = [ "poly0(apply(predef:int,[]))" ]
    | _ -> false);
  check "tuple element arrows are explicit" (match Cmi_check.find_value shared_checked "pair" with
    | Some { arity = None; language_shape = { structure = Some (Cmi_check.Tuple [ left; right ]); _ }; _ } ->
        left.result = Some "apply(predef:int,[])" && right.result = Some "apply(predef:int,[])"
    | _ -> false);
  check "function type alias is not granted a call signature" (match Cmi_check.find_value shared_checked "alias" with
    | Some { arity = None; language_shape = { result = None; structure = None; _ }; _ } -> true
    | _ -> false);
  check "record projection retains its full flattened CMI arrow" (match Cmi_check.find_value shared_checked "read_callback" with
    | Some { arity = Some 2;
             language_shape = { parameters = [ boxed; "poly0(apply(predef:int,[]))" ];
                                result = Some "apply(predef:int,[])"; _ };
             language_result = Some "apply(predef:int,[])"; _ } ->
        contains boxed "cmi:Z_cmi_shared.fn_box@"
    | _ -> false);
  let source_stage_result name =
    let cmi = Cmi_format.read_cmi Sys.argv.(1) in
    let rec first_result = function
      | Types.Sig_value (id, description, _) :: rest ->
          if Ident.name id = name then
            (match Types.get_desc description.Types.val_type with
             | Types.Tarrow (Asttypes.Nolabel, _, result, _) ->
                 canonical_type cmi (name ^ " source stage") result
             | _ -> fail (name ^ " lost its source-stage result"))
          else first_result rest
      | _ :: rest -> first_result rest
      | [] -> fail (name ^ " is missing from its real CMI")
    in
    first_result cmi.cmi_sign
  in
  let staged_shared =
    { shared with signatures = List.map (fun (signature : Unit_info.signature) ->
        if signature.export_name <> "return_add" && signature.export_name <> "read_callback" then signature
        else { signature with
          parameters = [ "eqref" ];
          language_result = source_stage_result signature.export_name }) shared.signatures }
  in
  let staged_checked = verify_bounded "one-source-stage nested closure" staged_shared in
  check "record projection has one source stage and a residual callback arrow"
    (match Cmi_check.find_value staged_checked "read_callback" with
     | Some { arity = Some 1;
              language_shape = { parameters = [ boxed; "poly0(apply(predef:int,[]))" ];
                                 result = Some "apply(predef:int,[])"; _ };
              language_result = Some "arrow(poly0(apply(predef:int,[])),apply(predef:int,[]))"; _ } ->
         contains boxed "cmi:Z_cmi_shared.fn_box@"
     | _ -> false);
  check "source-stage arity and residual arrow remain separate from full CMI arrows"
    (match Cmi_check.find_value staged_checked "return_add" with
     | Some { arity = Some 1; language_result;
              language_shape = { parameters = [ "poly0(apply(predef:int,[]))"; "poly0(apply(predef:int,[]))"; "poly0(apply(predef:int,[]))" ];
                                 result = Some "apply(predef:int,[])"; _ }; _ } ->
         List.find (fun (signature : Unit_info.signature) ->
           signature.export_name = "return_add") staged_shared.signatures
         |> fun (signature : Unit_info.signature) ->
            signature.language_result <> "predef:int" && language_result = Some signature.language_result
     | _ -> false);
  expect_error "source-stage result cannot flatten nested CMI arrows" "canonical arrow result relation differs"
    (fun () -> Cmi_check.verify { staged_shared with signatures = List.map (fun (signature : Unit_info.signature) ->
        if signature.export_name = "return_add" then { signature with language_result = "predef:int" }
        else signature) staged_shared.signatures });
  check "external function alias remains an unproven value path" (match Cmi_check.find_value main_checked "imported_alias" with
    | Some { arity = None; language_shape = { result = None; structure = None; _ }; _ } -> true
    | _ -> false);
  check "CMI path identity is canonical hexadecimal ASCII"
    (match Cmi_check.find_value shared_checked "shared", shared.cmi_digest with
     | Some { language_type; _ }, Known digest ->
         contains language_type ("cmi:Z_cmi_shared.box@" ^ digest ^ ",[])")
         && String.for_all (fun character -> Char.code character < 128) language_type
         && String.for_all (fun character ->
           (Char.code character >= Char.code '0' && Char.code character <= Char.code '9') ||
           (Char.code character >= Char.code 'a' && Char.code character <= Char.code 'f')) digest
     | _ -> false);
  check "predefined int distinguished from ref box" (match Cmi_check.find_value shared_checked "shared" with
    | Some { language_type; _ } -> contains language_type "cmi:Z_cmi_shared.box@" && not (contains language_type "predef:int")
    | None -> false);
  check "ML module aliases have no runtime field and cannot invent a value arrow"
    (alias_checked.values = [] && alias.exports = [] && alias.signatures = []);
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
        if signature.export_name = "add_via_closure" then { signature with parameters = [ "i32"; "eqref" ] } else signature)
        main.signatures
      in
      Cmi_check.verify { main with signatures });
  expect_error "missing closure signature" "lacks a typed signature"
    (fun () ->
      let signatures = List.filter (fun (signature : Unit_info.signature) -> signature.export_name <> "add_via_closure") main.signatures in
      Cmi_check.verify { main with signatures });
  expect_error "missing type identity" "type identities differ"
    (fun () -> Cmi_check.verify { main with type_identities = [] });
  let extra : Unit_info.export = { source_name = "invented"; ordinal = List.length main.exports; value_kind = `Eqref } in
  let omitted_value = (Option.get (List.find_opt (fun (export : Unit_info.export) ->
    export.source_name = "read_callback") shared.exports)).ordinal in
  expect_error "omitted runtime CMI value" "export identities/order differ"
    (fun () -> Cmi_check.verify { shared with
      exports = List.filter (fun (export : Unit_info.export) -> export.source_name <> "read_callback") shared.exports;
      type_identities = List.filter (fun (identity : Unit_info.type_identity) ->
        identity.identity <> Printf.sprintf "read_callback/%d" omitted_value) shared.type_identities;
      signatures = List.filter (fun (signature : Unit_info.signature) ->
        signature.export_name <> "read_callback") shared.signatures });
  expect_error "omitted runtime exception" "export identities/order differ"
    (fun () -> Cmi_check.verify { shared with
      exports = List.filter (fun (export : Unit_info.export) -> export.source_name <> "Shared_error") shared.exports;
      type_identities = List.filter (fun (identity : Unit_info.type_identity) ->
        not (String.starts_with ~prefix:"Shared_error/" identity.identity)) shared.type_identities });
  let alias_export : Unit_info.export = { source_name = "Main"; ordinal = 0; value_kind = `Eqref } in
  expect_error "invented ML alias runtime field" "export identities/order differ"
    (fun () -> Cmi_check.verify { alias with
      exports = [ alias_export ];
      type_identities = [ { Unit_info.scope = alias.module_name; identity = "Main/0";
        representation = "module-alias(unproven)" } ];
      main_module_block_size = 1 });
  expect_error "invented source export" "export identities/order differ"
    (fun () -> Cmi_check.verify { main with exports = main.exports @ [ extra ] });
  let transform_function export_name transform (info : Unit_info.t) =
    { info with signatures = List.map (fun (signature : Unit_info.signature) ->
        if signature.export_name = export_name then transform signature else signature) info.signatures }
  in
  expect_error "empty CMW runtime parameter list is not a zero-argument function" "closure parameter relation differs"
    (fun () -> Cmi_check.verify (transform_function "add_via_closure"
      (fun signature -> { signature with parameters = [] }) main));
  expect_error "missing arrow result provenance" "canonical arrow result relation differs"
    (fun () -> Cmi_check.verify (transform_function "add_via_closure"
      (fun signature -> { signature with language_result = "" }) main));
  expect_error "wrong arrow result provenance" "canonical arrow result relation differs"
    (fun () -> Cmi_check.verify (transform_function "add_via_closure"
      (fun signature -> { signature with language_result = "predef:unit" }) main));
  expect_error "wrong language arrow parameter" "canonical arrow parameter relation differs"
    (fun () -> Cmi_check.verify (transform_function "add_via_closure"
      (fun signature -> { signature with language_parameters = [ "predef:string"; "predef:int" ] }) main));
  expect_error "structured value cannot acquire a function signature" "invents a function signature"
    (fun () ->
      let call = (Option.get (List.find_opt (fun (signature : Unit_info.signature) ->
        signature.export_name = "partial") shared.signatures)) in
      Cmi_check.verify { shared with signatures = { call with export_name = "structured" } :: shared.signatures });
  expect_error "direct arrow requires Closure provenance" "lacks Closure value provenance"
    (fun () ->
      let exports = List.map (fun (export : Unit_info.export) ->
        if export.source_name = "partial" then { export with value_kind = `Eqref } else export) shared.exports in
      Cmi_check.verify { shared with exports });
  expect_error "unsigned direct arrow cannot remain an Eqref value" "lacks Closure value provenance"
    (fun () ->
      let exports = List.map (fun (export : Unit_info.export) ->
        if export.source_name = "partial" then { export with value_kind = `Eqref } else export) shared.exports in
      let signatures = List.filter (fun (signature : Unit_info.signature) ->
        signature.export_name <> "partial") shared.signatures in
      Cmi_check.verify { shared with exports; signatures });
  expect_error "non-arrow cannot masquerade as Closure" "marks a non-function CMI value as Closure"
    (fun () ->
      let exports = List.map (fun (export : Unit_info.export) ->
        if export.source_name = "alias" then { export with value_kind = `Closure } else export) shared.exports in
      Cmi_check.verify { shared with exports });
  expect_error "external alias cannot borrow another CMI's arrow proof" "invents a function signature"
    (fun () ->
      let imported_call = (Option.get (List.find_opt (fun (signature : Unit_info.signature) ->
        signature.export_name = "partial") shared.signatures)) in
      let imported_call = { imported_call with owner = main.module_name; export_name = "imported_alias" } in
      Cmi_check.verify { main with signatures = imported_call :: main.signatures });
  expect_error "unproven function alias remains untyped for calls" "invents a function signature"
    (fun () ->
      let call = (Option.get (List.find_opt (fun (signature : Unit_info.signature) ->
        signature.export_name = "partial") shared.signatures)) in
      Cmi_check.verify { shared with signatures = { call with export_name = "alias" } :: shared.signatures });
  expect_error "opaque record type is not an exact identity" "canonical language type differs"
    (fun () ->
      let ordinal = (List.find (fun (export : Unit_info.export) ->
        export.source_name = "structured") shared.exports).ordinal in
      let type_identities = List.map (fun (identity : Unit_info.type_identity) ->
        if identity.identity = Printf.sprintf "structured/%d" ordinal then
          { identity with representation = "eqref" } else identity)
        shared.type_identities in
      Cmi_check.verify { shared with type_identities });
  expect_error "empty representation cannot inherit CMI proof" "canonical language type differs"
    (fun () -> Cmi_check.verify { shared with type_identities = List.map (fun identity ->
        { identity with Unit_info.representation = "" }) shared.type_identities });
  expect_error "v1 call convention is not v2 provenance" "closure call convention differs"
    (fun () -> Cmi_check.verify (transform_function "partial"
      (fun signature -> { signature with convention = "CMW.call.ml-closure.v1:16-eqref-arguments,closure-block,exact-runtime-arity" }) shared));
  expect_error "unresolved compiler diagnostics cannot become CMI success" "unresolved compiler diagnostics"
    (fun () -> Cmi_check.verify { main with unknowns = [ "unsupported compiler record" ] });
  Printf.printf "PASS real melc CMI verification (%d/%d/%d exports; compiler/digest/sign/CRC/arity negatives)\n"
    (List.length shared.exports) (List.length main.exports) (List.length alias.exports)

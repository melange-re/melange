open Wasm_link
open Unit_info

module Cmi_format = Melange_compiler_libs.Cmi_format
module Config = Melange_compiler_libs.Config
module Types = Melange_compiler_libs.Types

let fail message = raise (Failure message)

let expect_error label fragment info =
  match Cmi_check.verify info with
  | exception Cmi_check.Error error ->
      let message = Cmi_check.error_to_string error in
      let length = String.length message and wanted = String.length fragment in
      let rec contains offset =
        offset + wanted <= length &&
        (String.sub message offset wanted = fragment || contains (offset + 1)) in
      if not (wanted = 0 || contains 0) then fail (label ^ ": " ^ message)
  | _ -> fail (label ^ ": unsupported type was admitted")

let base_info source =
  let cmi = Cmi_format.read_cmi source in
  let names = List.filter_map (fun item -> match item with
    | Types.Sig_value (id, _, _) | Types.Sig_module (id, _, _, _, _) | Types.Sig_typext (id, _, _, _) ->
        Some (Ident.name id)
    | _ -> None) cmi.cmi_sign in
  let exports = List.mapi (fun ordinal source_name ->
    { source_name; ordinal; value_kind = `Eqref }) names in
  let type_identities = List.map (fun (export : export) ->
    { scope = cmi.cmi_name;
      identity = Printf.sprintf "%s/%d" export.source_name export.ordinal;
      (* Deliberately no arrow evidence: the unsupported type must fail first. *)
      representation = "unsupported:producer-has-no-language-type-proof" }) exports in
  let cmi_all_cmi_crcs = List.map (fun (unit_name, digest) ->
    { unit_name; digest = Option.map Digest.to_hex digest }) cmi.cmi_crcs in
  let cmi_digest = match cmi_all_cmi_crcs with
    | { unit_name; digest = Some digest; _ } :: _ when unit_name = cmi.cmi_name -> Known digest
    | _ -> Unknown "missing own digest" in
  { format = current_format; version = current_version;
    report_abi = "CMW.report-abi.v1"; compiler_syntax = Config.version;
    compiler_revision = Known Git_commit.version; module_name = cmi.cmi_name;
    cmi_digest; cmi_path = Known source;
    cmi_sign = Known (Format.asprintf "%a" Melange_compiler_libs.Printtyp.signature cmi.cmi_sign);
    cmi_all_cmi_crcs; source_filename = Known (Filename.chop_suffix source ".cmi" ^ ".ml");
    output_prefix = Known (Filename.chop_suffix source ".cmi");
    main_module_block_size = List.length exports;
    required_globals = []; exports;
    export_shapes = List.map (fun (item : export) ->
      { source_name = item.source_name; shape = Wasm_shape.Shape.Unknown; stages = None; nested = None }) exports;
    type_identities; signatures = []; tags = [];
    canonical_root = cmi.cmi_name ^ "!";
    root_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor";
    registration_table = [];
    initialization_export = "initialize"; main_export = "main"; root_global_export = "unit_root";
    integer_representation = "signed-i31"; unknowns = [] }

let () =
  if Array.length Sys.argv <> 6 then
    fail "expected labelled, optional, polymorphic, over-arity and imported-arrow CMIs";
  let labelled = base_info Sys.argv.(1) in
  expect_error "labelled arrow" "labelled/optional arrows" labelled;
  expect_error "optional arrow" "labelled/optional arrows" (base_info Sys.argv.(2));
  expect_error "uninstantiated polymorphic function" "polymorphic type variables"
    (base_info Sys.argv.(3));
  let int = "predef:int" in
  let parameters = List.init 17 (fun _ -> int) in
  let representation = List.fold_right (fun parameter result ->
    "arrow(" ^ parameter ^ "," ^ result ^ ")") parameters int in
  let over_arity = base_info Sys.argv.(4) in
  let over_arity = { over_arity with
    exports = [ { source_name = "too_wide"; ordinal = 0; value_kind = `Closure } ];
    type_identities = [ { scope = "Z_cmi_over_arity"; identity = "too_wide/0"; representation } ];
    signatures = [ { owner = "Z_cmi_over_arity"; export_name = "too_wide";
      parameters = List.init 17 (fun _ -> "eqref"); results = [ "eqref" ];
      convention = "CMW.call.ml-closure.v2:16-eqref-arguments,closure-block,exact-runtime-arity";
      language_parameters = parameters; language_result = int } ] } in
  expect_error "arity 17 cannot exceed the bounded CMI closure" "arity exceeds" over_arity;
  expect_error "imported 17-argument alias remains outside the CMI closure" "arity exceeds"
    (base_info Sys.argv.(5));
  let complete = open_in_bin Sys.argv.(1) in
  let length = in_channel_length complete in
  let contents = really_input_string complete length in
  close_in complete;
  let truncated = Filename.temp_file "wasm-link-truncated" ".cmi" in
  Fun.protect ~finally:(fun () -> Sys.remove truncated) (fun () ->
    let output = open_out_bin truncated in
    output_string output (String.sub contents 0 (length / 2));
    close_out output;
    expect_error "truncated CMI" "trusted CMI" { labelled with cmi_path = Known truncated });
  print_endline "PASS real CMI labelled/optional/poly/arity/truncation rejection"

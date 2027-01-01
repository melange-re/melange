(* Byte-exact executable provenance at the existing CMI/CMW boundary.
   Fixtures are locally decoded before admission, just as production callers do. *)
open Wasm_shape

let fail label = failwith label
let check label value = if not value then fail label
let has text fragment =
  let n, m = String.length text, String.length fragment in
  let rec scan offset = offset + m <= n &&
    (String.equal (String.sub text offset m) fragment || scan (offset + 1)) in
  m = 0 || scan 0

let expect_error label fragment action =
  match action () with
  | () -> fail (label ^ ": accepted")
  | exception Cmw_wasm.Error error ->
      check (label ^ ": " ^ Cmw_wasm.error_to_string error)
        (has error.message fragment)
  | exception error -> fail (label ^ ": " ^ Printexc.to_string error)

let scalar : Shape.t = Shape.Non_function
let unknown : Shape.value = { shape = Unknown; stages = None; nested = None }
let unary : Shape.value = {
  shape = Arrow (scalar, scalar); stages = Some [1]; nested = Some (Result unknown)
}
let returned_binary : Shape.value = {
  shape = Arrow (scalar, Arrow (scalar, scalar));
  stages = Some [2]; nested = Some (Result unknown)
}
let via_first : Shape.value = {
  shape = Arrow (scalar, returned_binary.shape);
  stages = Some [1; 2]; nested = Some (Result returned_binary)
}
let zero_stage : Shape.value = {
  shape = Arrow (scalar, scalar); stages = Some [0; 1];
  nested = Some (Result unary)
}
let record : Shape.value = {
  shape = Record [("first", Unknown); ("second", unary.shape)];
  stages = None; nested = Some (Fields [unknown; unary])
}
let shape source_name (value : Shape.value) : Cmw_info.export_shape =
  { source_name; shape = value.shape; stages = value.stages; nested = value.nested }

let exports = [ "via_first"; "zero_stage"; "record"; "unknown" ]
let info : Cmw_info.t = {
  format = Cmw_info.current_format; version = Cmw_info.current_version;
  report_abi = "CMW.report-abi.v1";
  compiler_syntax = "test-syntax"; compiler_revision = Known "test-revision";
  module_name = "Rv_pair";
  cmi_digest = Known (String.make 32 '0');
  cmi_path = Known "rv_pair.cmi";
  cmi_sign = Known "byte-binding isolation test";
  cmi_all_cmi_crcs = [{ unit_name = "Rv_pair"; digest = Some (String.make 32 '0') }];
  source_filename = Known "rv_pair.ml"; output_prefix = Known "rv_pair";
  main_module_block_size = List.length exports;
  required_globals = [];
  exports = List.mapi (fun ordinal source_name ->
    ({ source_name; ordinal; value_kind = `Eqref } : Cmw_info.export)) exports;
  export_shapes = List.map2 shape exports [via_first; zero_stage; record; unknown];
  type_identities = List.mapi (fun ordinal source_name ->
    ({ scope = "Rv_pair"; identity = Printf.sprintf "%s/%d" source_name ordinal;
      representation = "eqref" } : Cmw_info.type_identity)) exports;
  signatures = [];
  tags = [({ owner = "melange.unit.Rv_pair"; export_name = "ocaml_exception";
            payload = ["eqref(original OCaml exception aggregate)"] } : Cmw_info.tag_signature)];
  canonical_root = "Rv_pair!";
  root_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor";
  registration_table = [({ import_module = "Rv_pair"; import_name = "Rv_pair";
    export_name = "unit_root"; function_name = "register_Rv_pair"; arity = 1 } : Cmw_info.registration)];
  initialization_export = "initialize"; main_export = "main";
  root_global_export = "unit_root"; integer_representation = "i31"; unknowns = []
}

let serialize builder = match Wasm_emit.Builder.serialize builder with
  | Ok bytes -> bytes
  | Error message -> fail message
let raw = serialize (Wasm_emit.Builder.create ())
let original = Cmw_info.encode info
let bound = Cmw_wasm.embed ~source:"rv_pair.wasm" ~metadata:original raw
let () =
  check "producer bytes" (String.equal (Cmw_wasm.metadata ~source:"bound" bound) original);
  ignore (Cmw_info.of_string ~source:"rv_pair.cmw" original)

let with_value name replacement (info : Cmw_info.t) =
  { info with Cmw_info.export_shapes = List.map (fun (entry : Cmw_info.export_shape) ->
      if String.equal name entry.source_name then shape name replacement else entry)
      info.export_shapes }
let returned_unary : Shape.value = {
  shape = Arrow (scalar, scalar); stages = Some [1]; nested = Some (Result unknown)
}
let split = with_value "via_first" {
  via_first with stages = Some [1; 1; 1];
    nested = Some (Result { returned_binary with stages = Some [1];
      nested = Some (Result returned_unary) })
} info
let no_zero = with_value "zero_stage" { zero_stage with stages = Some [1; 2] } info
let no_queue = with_value "zero_stage" { zero_stage with stages = Some [] } info
let no_callable = with_value "record" { record with nested = Some (Fields [unknown; unknown]) } info
let unknown_registration = { info with registration_table =
  info.registration_table @
  [{ import_module = "Host_unregistered"; import_name = "external";
     export_name = "unknown"; function_name = "unknown"; arity = 1 }] }

let source_changes = [
  "consistent-split", split; "zero-stage-erase", no_zero; "queue-erase", no_queue;
  "callable-field-erase", no_callable; "unknown-registration", unknown_registration
]

let write path data =
  let channel = open_out_bin path in
  Fun.protect ~finally:(fun () -> close_out_noerr channel)
    (fun () -> output_string channel data)
let remove path = try Sys.remove path with Sys_error _ -> ()
let raw_pair label metadata =
  let prefix = Filename.concat (Filename.get_temp_dir_name ()) ("cmw-wasm-pair-" ^ label) in
  let cmw_path, wasm_path = prefix ^ ".cmw", prefix ^ ".wasm" in
  Fun.protect ~finally:(fun () -> remove cmw_path; remove wasm_path) (fun () ->
    write cmw_path metadata; write wasm_path bound;
    Cmw_wasm.verify_unit ~cmw_path ~wasm_path ())
let pair (label, changed) =
  let metadata = Cmw_info.encode changed in
  ignore (Cmw_info.of_string ~source:(label ^ ".cmw") metadata);
  raw_pair label metadata

let () =
  pair ("original", info);
  List.iter (fun (label, changed) ->
    expect_error label "CMW bytes differ" (fun () -> pair (label, changed)))
    source_changes;
  expect_error "CMW trailing byte" "CMW bytes differ" (fun () ->
    raw_pair "trailing-byte" (original ^ "\000"));
  expect_error "missing section" "missing CMW producer provenance" (fun () ->
    ignore (Cmw_wasm.metadata ~source:"missing" raw));
  let duplicate = Buffer.create (2 * String.length bound) in
  Buffer.add_string duplicate bound;
  Buffer.add_string duplicate (String.sub bound (String.length raw)
    (String.length bound - String.length raw));
  expect_error "duplicate section" "duplicate CMW producer" (fun () ->
    ignore (Cmw_wasm.metadata ~source:"duplicate" (Buffer.contents duplicate)));
  expect_error "truncated section" "truncated Wasm section" (fun () ->
    ignore (Cmw_wasm.metadata ~source:"truncated" (String.sub bound 0 (String.length bound - 1))));
  expect_error "truncated custom name" "truncated Wasm custom-section name" (fun () ->
    ignore (Cmw_wasm.scan ~source:"name" "\000asm\001\000\000\000\000\001\127"));
  expect_error "header" "wrong Wasm magic/version" (fun () ->
    ignore (Cmw_wasm.scan ~source:"header" "not wasm"));
  print_endline "PASS CMW/Wasm byte binding, five review corruptions, bounds"

open Wasm_shape
open Shape
module Cmw_metadata = Cmw_info
module Unit_info = Cmw_info
module Cmj_metadata = Cmj_info

let current_format = Cmw_metadata.current_format
let current_version = Cmw_metadata.current_version
let default_limits = Cmw_metadata.default_limits
let error_to_string = Cmw_metadata.error_to_string

let fail label = raise (Failure label)

let check label condition = if not condition then fail label

let expect_unit_error label predicate action =
  match action () with
  | exception Cmw_metadata.Error error ->
      check (label ^ ": " ^ error_to_string error) (predicate error.message)
  | exception exn -> fail (label ^ ": unexpected " ^ Printexc.to_string exn)
  | _ -> fail (label ^ ": malformed metadata was accepted")

let contains text fragment =
  let text_length = String.length text and fragment_length = String.length fragment in
  let rec loop offset =
    offset + fragment_length <= text_length
    && (String.sub text offset fragment_length = fragment || loop (offset + 1))
  in
  fragment_length = 0 || loop 0

let has fragment message = contains message fragment

let self_native_tag module_name : Unit_info.tag_signature =
  { owner = "melange.unit." ^ module_name; export_name = "ocaml_exception";
    payload = [ "eqref(original OCaml exception aggregate)" ] }

let self_registration module_name : Unit_info.registration =
  { import_module = module_name; import_name = module_name; export_name = "unit_root";
    function_name = "register_" ^ module_name; arity = 1 }

let root_registration module_name : Unit_info.registration =
  { import_module = module_name; import_name = module_name; export_name = "unit_root";
    function_name = "register_" ^ module_name; arity = 1 }

let make ?(required_globals : Unit_info.required_global list = [])
    ?(exports : Unit_info.export list = [])
    ?(registration_table : Unit_info.registration list = []) module_name : Unit_info.t =
  let registration_table = match registration_table with [] -> [ self_registration module_name ] | table -> table in
  { format = current_format; version = current_version;
    report_abi = "CMW.report-abi.v1"; compiler_syntax = "test-syntax";
    compiler_revision = Unit_info.Known "test-revision"; module_name;
    cmi_digest = Unit_info.Known (String.make 32 '0');
    cmi_path = Unit_info.Known (String.lowercase_ascii module_name ^ ".cmi");
    cmi_sign = Unit_info.Known "val test : int\n";
    cmi_all_cmi_crcs = [ { unit_name = module_name; digest = Some (String.make 32 '0') } ];
    source_filename = Unit_info.Known (String.lowercase_ascii module_name ^ ".ml");
    output_prefix = Unit_info.Known (String.lowercase_ascii module_name);
    main_module_block_size = List.length exports; required_globals; exports;
    export_shapes = List.map (fun (item : Unit_info.export) ->
      match item.value_kind with
      | `Eqref -> ({ source_name = item.source_name; shape = Non_function; stages = None; nested = None } : Unit_info.export_shape)
      | `Closure -> ({ source_name = item.source_name; shape = Arrow (Non_function, Non_function); stages = Some [1]; nested = None } : Unit_info.export_shape)) exports;
    type_identities = List.map (fun (item : Unit_info.export) ->
      ({ scope = module_name; identity = Printf.sprintf "%s/%d" item.source_name item.ordinal;
        representation = "eqref" } : Unit_info.type_identity)) exports;
    signatures = []; tags = [ self_native_tag module_name ];
    canonical_root = module_name ^ "!";
    root_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor"; registration_table;
    initialization_export = "initialize"; main_export = "Main";
    root_global_export = "unit_root"; integer_representation = "i31"; unknowns = [] }

let export ?(value_kind = `Eqref) source_name ordinal : Unit_info.export = { source_name; ordinal; value_kind }

let root module_name : Unit_info.required_global = { module_name; export_name = "unit_root"; kind = Module_root }
let tag module_name export_name : Unit_info.required_global = { module_name; export_name; kind = Exception_symbol }

module Fixture = struct
  let encode (info : Unit_info.t) =
    let buffer = Buffer.create 256 in
    let byte value = Buffer.add_char buffer (Char.chr value) in
    let u32 value =
      for shift = 0 to 24 do
        if shift mod 8 = 0 then Buffer.add_char buffer (Char.chr ((value lsr shift) land 0xff))
      done
    in
    let string value = u32 (String.length value); Buffer.add_string buffer value in
    let list encode_item values = u32 (List.length values); List.iter encode_item values in
    let evidence_item = function
      | Unit_info.Known value -> byte 1; string value
      | Unknown reason -> byte 0; string reason
    in
    Buffer.add_string buffer "MCMW";
    u32 info.version;
    string info.format;
    string info.report_abi; string info.compiler_syntax; evidence_item info.compiler_revision;
    string info.module_name;
    evidence_item info.cmi_digest;
    evidence_item info.cmi_path;
    evidence_item info.cmi_sign;
    list (fun (item : Unit_info.cmi_crc) ->
      string item.unit_name;
      match item.digest with None -> byte 0 | Some digest -> byte 1; string digest) info.cmi_all_cmi_crcs;
    evidence_item info.source_filename;
    evidence_item info.output_prefix;
    u32 info.main_module_block_size;
    list (fun (item : Unit_info.required_global) ->
      string item.module_name; string item.export_name;
      byte (match item.kind with Module_root -> 0 | Exception_symbol -> 1)) info.required_globals;
    list (fun (item : Unit_info.export) ->
      string item.source_name; u32 item.ordinal;
      byte (match item.value_kind with `Eqref -> 0 | `Closure -> 1)) info.exports;
    list (fun (item : Unit_info.export_shape) ->
      string item.source_name;
      let rec shape value = match value with
        | Shape.Unknown -> byte 0
        | Shape.Non_function -> byte 1
        | Shape.Variable id -> byte 2; u32 id
        | Shape.Arrow (parameter, result) -> byte 3; shape parameter; shape result
        | Shape.Tuple fields -> byte 4; list shape fields
        | Shape.List field -> byte 5; shape field
        | Shape.Array fields -> byte 6; list shape fields
        | Shape.Record fields ->
            byte 7;
            list (fun (name, field) -> string name; shape field) fields
      in
      let rec nested = function
        | Shape.Result body -> byte 1; value body
        | Shape.Fields fields -> byte 2; list value fields
      and value (item : Shape.value) =
        shape item.shape;
        (match item.stages with None -> byte 0 | Some stages -> byte 1; list u32 stages);
        match item.nested with None -> byte 0 | Some nesting -> nested nesting
      in
      value { Shape.shape = item.shape; stages = item.stages; nested = item.nested }) info.export_shapes;
    list (fun (item : Unit_info.type_identity) ->
      string item.scope; string item.identity; string item.representation) info.type_identities;
    list (fun (item : Unit_info.signature) ->
      string item.owner; string item.export_name; list string item.parameters;
      list string item.results; string item.convention;
      list string item.language_parameters; string item.language_result) info.signatures;
    list (fun (item : Unit_info.tag_signature) ->
      string item.owner; string item.export_name; list string item.payload) info.tags;
    string info.canonical_root;
    string info.root_layout;
    list (fun (item : Unit_info.registration) ->
      string item.import_module; string item.import_name; string item.export_name;
      string item.function_name; u32 item.arity) info.registration_table;
    string info.initialization_export; string info.main_export; string info.root_global_export;
    string info.integer_representation; list string info.unknowns;
    Buffer.contents buffer
end

let names (infos : Unit_info.t list) = List.map (fun (info : Unit_info.t) -> info.module_name) infos
let encoded unit = Fixture.encode unit
let decode ?(source = "fixture.cmw") contents = Unit_info.of_string ~source contents

let mutate contents offset value =
  let copy = Bytes.of_string contents in
  Bytes.set copy offset (Char.chr value);
  Bytes.to_string copy

let find_fragment label contents fragment =
  let rec loop offset =
    if offset + String.length fragment > String.length contents then fail (label ^ ": fragment absent")
    else if String.sub contents offset (String.length fragment) = fragment then offset
    else loop (offset + 1)
  in
  loop 0

(* Derive a stable prefix with the production shape encoder; only the one-byte
   nested tag immediately following it is hand-addressed by the mutation test. *)
let value_prefix (item : Shape.value) =
  let buffer = Buffer.create 64 in
  let byte value = Buffer.add_char buffer (Char.chr value) in
  let u32 value =
    List.iter (fun shift -> byte ((value lsr shift) land 0xff)) [ 0; 8; 16; 24 ]
  in
  List.iter
    (function `Atom atom -> byte atom | `String text -> u32 (String.length text); Buffer.add_string buffer text)
    (Shape.encode item.shape);
  (match item.stages with
  | None -> byte 0
  | Some stages -> byte 1; u32 (List.length stages); List.iter u32 stages);
  Buffer.contents buffer

let () =
  let shared = make ~exports:[ export "shared" 0; export "add" 1 ] "Z_wasm_shared" in
  let main = make ~required_globals:[ root "Z_wasm_shared" ]
    ~exports:[ export "check" 0 ] "A_wasm_main" in
  let restored = decode (encoded shared) in
    check "valid CMW v4 roundtrip" (restored = shared);
  check "test reference and production encoders agree" (encoded shared = Unit_info.encode shared);
  check "v4 encoding is deterministic" (encoded shared = encoded shared);
  let closure_fixture = make ~exports:[ export ~value_kind:`Closure "add" 0 ] "Z_wasm_shared" in
  check "Closure/Eqref value-kind tags are distinct and stable"
    (decode (encoded closure_fixture) = closure_fixture && (decode (encoded shared)).exports <> closure_fixture.exports);
  let complete = encoded main in
  for length = 0 to String.length complete - 1 do
    expect_unit_error "truncation" (fun message -> contains message "truncated" || contains message "exceeds")
      (fun () -> decode (String.sub complete 0 length))
  done;
  expect_unit_error "trailing data" (has "trailing") (fun () -> decode (complete ^ "\000"));
  expect_unit_error "magic" (has "wrong CMW magic") (fun () -> decode (mutate complete 0 88));
  expect_unit_error "v1 version mismatch" (has "unsupported CMW version 1") (fun () -> decode (mutate complete 4 1));
  let module_offset = find_fragment "module" complete "A_wasm_main" in
  expect_unit_error "invalid UTF8" (fun message -> contains message "invalid UTF-8" || contains message "module identity")
    (fun () -> decode (mutate complete module_offset 0xff));
  expect_unit_error "duplicate required global" (has "duplicate required global")
    (fun () -> decode (encoded (make ~required_globals:[ root "Z_wasm_shared"; root "Z_wasm_shared" ] "A_wasm_main")));
  expect_unit_error "duplicate export" (has "duplicate export source name")
    (fun () -> decode (encoded (make ~exports:[ export "same" 0; export "same" 1 ] "A_wasm_main")));
  expect_unit_error "duplicate ordinal" (has "duplicate export ordinal")
    (fun () -> decode (encoded (make ~exports:[ export "left" 0; export "right" 0 ] "A_wasm_main")));
  expect_unit_error "bad module" (has "module identity")
    (fun () -> decode (encoded (make "not_a_unit")));
  expect_unit_error "bad source identity" (has "source/export identifier")
    (fun () -> decode (encoded (make ~exports:[ export "not javascript()" 0 ] "A_wasm_main")));
  expect_unit_error "unknown required kind" (has "unknown required-global kind")
    (fun () ->
      let tag_unit = make ~required_globals:[ tag "Z_wasm_shared" "Packet" ] "A_wasm_main" in
      let bytes = encoded tag_unit in
      let offset = find_fragment "tag export" bytes "Packet" + String.length "Packet" in
      decode (mutate bytes offset 9));
  let limited = { default_limits with max_bytes = 64 } in
  expect_unit_error "total cap" (has "max_bytes") (fun () -> Unit_info.of_string ~limits:limited ~source:"cap" complete);
  expect_unit_error "stream cap" (has "max_bytes") (fun () ->
    let path = Filename.temp_file "wasm-link-cap" ".cmw" in
    Fun.protect ~finally:(fun () -> Sys.remove path) (fun () ->
      let channel = open_out_bin path in
      output_string channel complete; close_out channel;
      let input = open_in_bin path in
      Fun.protect ~finally:(fun () -> close_in_noerr input)
        (fun () -> Unit_info.read ~limits:limited ~source:path input)));
  let complete_shape : Unit_info.export_shape = { source_name = "add"; shape = Arrow (Non_function, Arrow (Non_function, Non_function)); stages = Some [1; 0]; nested = None } in
  let retained_zero =
    { closure_fixture with
      export_shapes = [ complete_shape ];
      signatures =
        [ { owner = "Z_wasm_shared"; export_name = "add"; parameters = [ "eqref" ];
            results = [ "eqref" ]; convention = "typed-closure";
            language_parameters = [ "predef:int"; "predef:unit" ];
            language_result = "predef:int" } ] }
  in
  check "one physical argument and retained zero result stage round-trip"
    (decode (encoded retained_zero) = retained_zero);
  let dynamic_callable = { retained_zero with export_shapes = [ { complete_shape with stages = None } ] } in
  check "dynamic callable retains its CMI envelope without invented staging"
    (decode (encoded dynamic_callable) = dynamic_callable);
  expect_unit_error "an annotation alone has no callable envelope"
    (has "no callable staging evidence or physical arrow envelope")
    (fun () -> decode (encoded { dynamic_callable with
      export_shapes = [ { complete_shape with shape = Non_function; stages = None } ] }));
  expect_unit_error "an empty stage list cannot establish a callable envelope"
    (has "no callable staging evidence or physical arrow envelope")
    (fun () -> decode (encoded { dynamic_callable with
      export_shapes = [ { complete_shape with stages = Some [] } ] }));
  check "leading-zero activations retain their later positive physical stage"
    (let candidate = { retained_zero with
       export_shapes = [ { complete_shape with stages = Some [0; 1; 1] } ] }
     in decode (encoded candidate) = candidate);
  expect_unit_error "zero-only stages do not establish a typed physical parameter vector"
    (has "only zero-stage activations")
    (fun () ->
      decode
        (encoded
           { retained_zero with export_shapes = [ { complete_shape with stages = Some [0] } ] }));
  expect_unit_error "first stage must match the physical argument vector"
    (has "typed signature and export staging disagree")
    (fun () ->
      decode
        (encoded
           { retained_zero with export_shapes = [ { complete_shape with stages = Some [2; 0] } ] }));
  let complete_shape : Unit_info.export_shape = { source_name = "check"; shape = Tuple [ Arrow (Non_function, Non_function); Non_function ]; stages = Some [0; 1]; nested = None } in
  let shapes = { main with export_shapes = [ { source_name = "check"; shape = complete_shape.shape; stages = complete_shape.stages; nested = None } ] } in
  check "shape preservation" ((decode (encoded shapes)).export_shapes = shapes.export_shapes);
  let bare shape : Shape.value = { shape; stages = None; nested = None } in
  let unary : Shape.value =
    { shape = Arrow (Non_function, Non_function); stages = Some [1]; nested = None }
  in
  let callable_pair : Shape.value =
    { shape = Tuple [unary.shape; Non_function]; stages = None;
      nested = Some (Fields [unary; bare Non_function]) }
  in
  let returning_pair : Shape.value =
    { shape = Arrow (Non_function, callable_pair.shape); stages = Some [1];
      nested = Some (Result callable_pair) }
  in
  let recursive =
    { main with export_shapes =
      [ { source_name = "check"; shape = returning_pair.shape;
          stages = returning_pair.stages; nested = returning_pair.nested } ] }
  in
  let recursive_bytes = Unit_info.encode recursive in
  check "recursive reference bytes match production encoding"
    (encoded recursive = recursive_bytes);
  check "function results and projected callable fields round-trip"
    ((decode recursive_bytes).export_shapes = recursive.export_shapes);
  for length = 0 to String.length recursive_bytes - 1 do
    expect_unit_error "recursive truncation"
      (fun message -> contains message "truncated" || contains message "exceeds")
      (fun () -> decode (String.sub recursive_bytes 0 length))
  done;
  let prefix = value_prefix returning_pair in
  let nested_tag = find_fragment "nested root value" recursive_bytes prefix + String.length prefix in
  expect_unit_error "unknown nested evidence tag" (has "unknown nested staging tag 9")
    (fun () -> decode (mutate recursive_bytes nested_tag 9));
  let export_value value =
    { main with export_shapes =
      [ { source_name = "check"; shape = value.Shape.shape;
          stages = value.stages; nested = value.nested } ] }
  in
  let zero_activation =
    let scalar = bare Non_function in
    let final = { unary with stages = Some [1]; nested = Some (Result scalar) } in
    let intermediate = { unary with stages = Some [1; 1]; nested = Some (Result final) } in
    export_value { unary with stages = Some [0; 1; 1]; nested = Some (Result intermediate) }
  in
  check "zero-stage callable result retains the complete returned closure"
    ((decode (encoded zero_activation)).export_shapes = zero_activation.export_shapes);
  expect_unit_error "nested result requires an actual arrow container" (has "invalid or unbounded")
    (fun () -> decode (encoded (export_value
      { shape = Non_function; stages = None; nested = Some (Result unary) })));
  expect_unit_error "nested field count must match its physical container" (has "invalid or unbounded")
    (fun () -> decode (encoded (export_value
      { callable_pair with shape = Tuple [Non_function] })));
  expect_unit_error "nested stages remain numerically bounded"
    (fun message -> has "export callable stage exceeds" message || has "invalid or unbounded" message)
    (fun () -> decode (encoded (export_value
      { unary with nested = Some (Result { unary with stages = Some [17] }) })));
  let rec result_chain depth =
    if depth = 0 then unary
    else
      let body = result_chain (depth - 1) in
      { unary with nested = Some (Result body) }
  in
  expect_unit_error "nested evidence depth is bounded"
    (fun message ->
      has "nested staging evidence exceeds" message
      || has "export shape nesting exceeds its configured bound" message)
    (fun () -> decode (encoded (export_value (result_chain (Shape.max_depth + 1)))));
  let without_witness = export_value { callable_pair with nested = None } in
  check "absent nested evidence remains absent"
    ((decode (encoded without_witness)).export_shapes = without_witness.export_shapes);
  let nested_shape = Record [ "int-array", Array [ Non_function; Non_function ]; "typed-ref", Tuple [ Non_function ]; "call", Arrow (Non_function, Non_function) ] in
  let zero_stage_shapes = { shared with export_shapes = List.map (fun (item : Unit_info.export_shape) -> { item with shape = nested_shape; stages = Some [0] }) shared.export_shapes } in
  check "records arrays and zero-argument calls round-trip" ((decode (encoded zero_stage_shapes)).export_shapes = zero_stage_shapes.export_shapes);
let repeated_stages = { zero_stage_shapes with export_shapes = List.map (fun (item : Unit_info.export_shape) -> { item with stages = Some [1; 1; 1] }) zero_stage_shapes.export_shapes } in
  check "repeated residual arities preserve their semantic order" ((decode (encoded repeated_stages)).export_shapes = repeated_stages.export_shapes);
  let nonmonotonic_stages = { repeated_stages with export_shapes = List.map (fun (item : Unit_info.export_shape) -> { item with stages = Some [2; 1; 2] }) repeated_stages.export_shapes } in
  check "residual staging is not numerically sorted" ((decode (encoded nonmonotonic_stages)).export_shapes = nonmonotonic_stages.export_shapes);
  expect_unit_error "stages remain numerically bounded"
    (fun message -> has "invalid or unbounded" message || has "export callable stage exceeds the configured bound" message)
    (fun () -> decode (encoded { zero_stage_shapes with export_shapes = List.map (fun (item : Unit_info.export_shape) -> { item with stages = Some [17] }) zero_stage_shapes.export_shapes }));
  expect_unit_error "shape coverage must exactly match exports" (has "export shapes must cover every export")
    (fun () -> decode (encoded { shared with export_shapes = [] }));
  expect_unit_error "shape field has bounded validation" (has "empty field name")
    (fun () -> decode (encoded { shared with export_shapes = List.map (fun (item : Unit_info.export_shape) -> { item with shape = Record ["", Unknown] }) shared.export_shapes }));
  expect_unit_error "v2 CMW rejected" (has "unsupported CMW version 2") (fun () -> decode (mutate complete 4 2));
  Printf.printf "PASS bounded CMW v4 codec and recursive export-shape checks (including %d truncation controls)\n"
    (String.length complete + String.length recursive_bytes);
  let cmj_fixture body = Digest.string body ^ body in
  let cmj_body = Marshal.to_string [| "add"; "shared" |] [] in
  let cmj_bytes = cmj_fixture cmj_body in
  let decode_cmj ~source:_ ~body =
    check "CMJ body is passed without its digest header" (body = cmj_body);
    (Marshal.from_string body 0 : string array)
  in
  check "binary CMJ names and ordinals round-trip"
    (Cmj_metadata.of_string ~decode:decode_cmj ~source:"fixture.cmj" cmj_bytes = [| "add"; "shared" |]);
  let broken_cmj = Bytes.of_string cmj_bytes in
  Bytes.set broken_cmj 20 'X';
  (match Cmj_metadata.of_string ~decode:decode_cmj ~source:"bad.cmj" (Bytes.to_string broken_cmj) with
  | exception Cmj_metadata.Error message -> check "CMJ digest check" (has "digest mismatch" message)
  | _ -> fail "CMJ corruption was accepted");
  let truncated_cmj_body = String.make 7 '\000' in
  let truncated_cmj = Digest.string truncated_cmj_body ^ truncated_cmj_body in
  (match Cmj_metadata.of_string ~decode:decode_cmj ~source:"short.cmj" truncated_cmj with
  | exception Cmj_metadata.Error message -> check "CMJ body failure" (has "invalid CMJ Marshal metadata" message)
  | _ -> fail "CMJ malformed body was accepted");
  print_endline "PASS bounded CMJ digest and ordered export-identity codec"

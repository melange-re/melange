open Wasm_link
open Unit_info
module Shape = Wasm_shape.Shape

let fail label = raise (Failure label)

let check label condition = if not condition then fail label

let expect_unit_error label predicate action =
  match action () with
  | exception Unit_info.Error error ->
      check (label ^ ": " ^ error_to_string error) (predicate error.message)
  | exception exn -> fail (label ^ ": unexpected " ^ Printexc.to_string exn)
  | _ -> fail (label ^ ": malformed metadata was accepted")

let expect_graph_error label predicate action =
  match action () with
  | exception Graph.Error error ->
      check (label ^ ": " ^ Graph.error_to_string error) (predicate (Graph.error_to_string error))
  | exception exn -> fail (label ^ ": unexpected " ^ Printexc.to_string exn)
  | _ -> fail (label ^ ": invalid root graph was accepted")

let contains text fragment =
  let text_length = String.length text and fragment_length = String.length fragment in
  let rec loop offset =
    offset + fragment_length <= text_length
    && (String.sub text offset fragment_length = fragment || loop (offset + 1))
  in
  fragment_length = 0 || loop 0

let has fragment message = contains message fragment

let expect_semantic_error label fragment action =
  match action () with
  | exception Semantic_check.Error error ->
      check (label ^ ": " ^ Semantic_check.error_to_string error) (contains (Semantic_check.error_to_string error) fragment)
  | exception exn -> fail (label ^ ": unexpected " ^ Printexc.to_string exn)
  | _ -> fail (label ^ ": bad cross-unit metadata was accepted")

let self_native_tag module_name =
  { owner = "melange.unit." ^ module_name; export_name = "ocaml_exception";
    payload = [ "eqref(original OCaml exception aggregate)" ] }

let self_registration module_name =
  { import_module = module_name; import_name = module_name; export_name = "unit_root";
    function_name = "register_" ^ module_name; arity = 1 }

let root_registration module_name =
  { import_module = module_name; import_name = module_name; export_name = "unit_root";
    function_name = "register_" ^ module_name; arity = 1 }

let make ?(required_globals = []) ?(exports = []) ?(registration_table = []) module_name =
  let registration_table = match registration_table with [] -> [ self_registration module_name ] | table -> table in
  { format = current_format; version = current_version;
    report_abi = "CMW.report-abi.v1"; compiler_syntax = "test-syntax";
    compiler_revision = Known "test-revision"; module_name;
    cmi_digest = Known (String.make 32 '0');
    cmi_path = Known (String.lowercase_ascii module_name ^ ".cmi");
    cmi_sign = Known "val test : int\n";
    cmi_all_cmi_crcs = [ { unit_name = module_name; digest = Some (String.make 32 '0') } ];
    source_filename = Known (String.lowercase_ascii module_name ^ ".ml");
    output_prefix = Known (String.lowercase_ascii module_name);
    main_module_block_size = List.length exports; required_globals; exports;
    export_shapes = List.map (fun (item : Unit_info.export) ->
      match item.value_kind with
      | `Eqref -> { source_name = item.source_name; shape = Wasm_shape.Shape.Unknown; stages = None; nested = None }
      | `Closure ->
          let open Wasm_shape.Shape in
          { source_name = item.source_name; shape = Arrow (Non_function, Non_function); stages = Some [1]; nested = None }) exports;
    type_identities = List.map (fun (item : export) ->
      { scope = module_name; identity = Printf.sprintf "%s/%d" item.source_name item.ordinal;
        representation = "eqref" }) exports;
    signatures = []; tags = [ self_native_tag module_name ];
    canonical_root = module_name ^ "!";
    root_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor"; registration_table;
    initialization_export = "initialize"; main_export = "Main";
    root_global_export = "unit_root"; integer_representation = "i31"; unknowns = [] }

let export ?(value_kind = `Eqref) source_name ordinal = { source_name; ordinal; value_kind }
let root module_name = { module_name; export_name = "unit_root"; kind = Module_root }
let tag module_name export_name = { module_name; export_name; kind = Exception_symbol }

module Fixture = struct
  let encode info =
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
      | Known value -> byte 1; string value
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
      let rec encode_shape = function
        | Shape.Unknown -> byte 0
        | Shape.Non_function -> byte 1
        | Shape.Variable id -> byte 2; u32 id
        | Shape.Arrow (parameter, result) -> byte 3; encode_shape parameter; encode_shape result
        | Shape.Tuple fields -> byte 4; list encode_shape fields
        | Shape.List field -> byte 5; encode_shape field
        | Shape.Array fields -> byte 6; list encode_shape fields
        | Shape.Record fields ->
            byte 7;
            list (fun (name, field) -> string name; encode_shape field) fields
      in
      string item.source_name;
      let rec value (item : Shape.value) =
        encode_shape item.shape;
        (match item.stages with None -> byte 0 | Some stages -> byte 1; list u32 stages);
        match item.nested with
        | None -> byte 0
        | Some (Shape.Result body) -> byte 1; value body
        | Some (Shape.Fields fields) -> byte 2; list value fields
      in
      value { shape = item.shape; stages = item.stages; nested = item.nested })
    info.export_shapes;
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
    list (fun item ->
      string item.import_module; string item.import_name; string item.export_name;
      string item.function_name; u32 item.arity) info.registration_table;
    string info.initialization_export; string info.main_export; string info.root_global_export;
    string info.integer_representation; list string info.unknowns;
    Buffer.contents buffer
end

let names (infos : Unit_info.t list) = List.map (fun info -> info.module_name) infos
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

let () =
  let shared = make ~exports:[ export "shared" 0; export "add" 1 ] "Z_wasm_shared" in
  let main = make ~required_globals:[ root "Z_wasm_shared" ]
    ~exports:[ export "check" 0 ] "A_wasm_main" in
  let restored = decode (encoded shared) in
  check "valid CMW v4 roundtrip" (restored = shared);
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
  let plan = Graph.plan [ main; shared ] ~roots:[ "A_wasm_main" ] in
  check "dependency order contradicts lexical order" (names plan.initialization_order = [ "Z_wasm_shared"; "A_wasm_main" ]);
  check "instantiation follows provider DAG" (names plan.instantiation_order = [ "Z_wasm_shared"; "A_wasm_main" ]);
  let unrelated = make ~exports:[ export "effect" 0 ] "M_effect_only" in
  let multi = Graph.plan [ main; unrelated; shared ] ~roots:[ "M_effect_only"; "A_wasm_main" ] in
  check "explicit roots and input order retained" (names multi.initialization_order = [ "M_effect_only"; "Z_wasm_shared"; "A_wasm_main" ]);
  let exception_only = make ~required_globals:[ tag "Z_wasm_shared" "Packet" ] "A_wasm_main" in
  let tag_plan = Graph.plan [ exception_only; shared ] ~roots:[ "A_wasm_main" ] in
  check "tag provider linked but not initialized" (names tag_plan.instantiation_order = [ "Z_wasm_shared"; "A_wasm_main" ]);
  check "exception is not an initialization edge" (names tag_plan.initialization_order = [ "A_wasm_main" ]);
  expect_graph_error "missing root" (has "requires Z_wasm_shared")
    (fun () -> Graph.plan [ main ] ~roots:[ "A_wasm_main" ]);
  expect_graph_error "unknown explicit root" (has "no supplied CMW")
    (fun () -> Graph.plan [ main; shared ] ~roots:[ "Absent" ]);
  expect_graph_error "duplicate unit" (has "duplicate CMW unit")
    (fun () -> Graph.plan [ main; main ] ~roots:[ "A_wasm_main" ]);
  expect_graph_error "duplicate root" (has "duplicate requested root")
    (fun () -> Graph.plan [ main; shared ] ~roots:[ "A_wasm_main"; "A_wasm_main" ]);
  let left = make ~required_globals:[ root "B_cycle" ] "A_cycle" in
  let right = make ~required_globals:[ root "A_cycle" ] "B_cycle" in
  expect_graph_error "root cycle" (fun message -> contains message "A_cycle" && contains message "B_cycle" && contains message "unsupported recursive")
    (fun () -> Graph.plan [ left; right ] ~roots:[ "A_cycle" ]);
  let typed_shared = make ~exports:[ export ~value_kind:`Closure "add" 0 ] "Z_typed_shared" in
  let typed_shared = { typed_shared with
    export_shapes = [ { source_name = "add"; shape = Shape.Arrow (Shape.Non_function, Shape.Non_function); stages = Some [2]; nested = None } ];
    signatures = [ { owner = "Z_typed_shared"; export_name = "add";
      parameters = [ "eqref"; "eqref" ]; results = [ "eqref" ]; convention = "typed-closure";
      language_parameters = [ "predef:int"; "predef:int" ]; language_result = "predef:int" } ] }
  in
  let typed_main = make ~required_globals:[ root "Z_typed_shared" ]
    ~exports:[ export "check" 0 ]
    ~registration_table:[ self_registration "A_typed_main"; root_registration "Z_typed_shared" ]
    "A_typed_main"
  in
  let typed_main = { typed_main with tags = [ self_native_tag "Z_typed_shared" ] } in
  let checked =
    try Semantic_check.validate_with_dependencies [ typed_main; typed_shared ] [ "A_typed_main" ] with
    | Semantic_check.Error error -> fail ("positive semantic root check: " ^ Semantic_check.error_to_string error)
  in
  check "semantic root registration graph" (names checked.initialization_order = [ "Z_typed_shared"; "A_typed_main" ]);
  let typed_staged = { typed_shared with
    export_shapes = [ { source_name = "add"; shape = Shape.Arrow (Shape.Unknown, Shape.Arrow (Shape.Unknown, Shape.Unknown)); stages = Some [1; 2]; nested = None } ];
    signatures = List.map (fun signature ->
    { signature with
      parameters = [ "eqref" ];
      language_parameters = [ "predef:int"; "predef:int"; "predef:int" ];
      language_result = "arrow(predef:int,predef:int)" }) typed_shared.signatures }
  in
  expect_unit_error "empty canonical arrow evidence" (has "incomplete typed signature")
    (fun () -> decode (encoded { typed_shared with signatures = List.map (fun signature ->
      { signature with language_parameters = []; language_result = "" }) typed_shared.signatures }));
  expect_unit_error "half-present canonical arrow evidence" (has "partial canonical CMI arrow signature")
    (fun () -> decode (encoded { typed_shared with signatures = List.map (fun signature ->
      { signature with language_result = "" }) typed_shared.signatures }));
  check "physical first stage with complete residual CMI prefix round-trips"
    (decode (encoded typed_staged) = typed_staged);
  (try ignore (Semantic_check.validate_with_dependencies [ typed_main; typed_staged ] [ "A_typed_main" ])
   with Semantic_check.Error error -> fail ("source-stage semantic prefix: " ^ Semantic_check.error_to_string error));
  expect_semantic_error "runtime stage cannot exceed complete CMI prefix" "inconsistent CMW v2 signature"
    (fun () ->
      let invalid = { typed_staged with signatures = List.map (fun signature ->
        { signature with parameters = [ "eqref"; "eqref" ]; language_parameters = [ "predef:int" ] }) typed_staged.signatures }
      in
      Semantic_check.validate_with_dependencies [ invalid ] [ "Z_typed_shared" ]);
  expect_semantic_error "duplicate typed signature" "duplicate signature"
    (fun () ->
      let invalid = { typed_shared with signatures = typed_shared.signatures @ typed_shared.signatures } in
      Semantic_check.validate_with_dependencies [ invalid ] [ "Z_typed_shared" ]);
  let middle = make ~required_globals:[ root "Z_typed_shared" ]
    ~registration_table:[ self_registration "B_alias"; root_registration "Z_typed_shared" ] "B_alias" in
  let middle = { middle with tags = [ self_native_tag "Z_typed_shared" ] } in
  let outer = make ~required_globals:[ root "B_alias" ]
    ~registration_table:[ self_registration "A_alias"; root_registration "B_alias" ] "A_alias" in
  let outer = { outer with tags = [ self_native_tag "Z_typed_shared" ] } in
  let chained =
    try Semantic_check.validate_with_dependencies [ outer; middle; typed_shared ] [ "A_alias" ] with
    | Semantic_check.Error error -> fail ("positive alias-chain check: " ^ Semantic_check.error_to_string error)
  in
  check "tag re-export chain preserves defining owner"
    (names chained.initialization_order = [ "Z_typed_shared"; "B_alias"; "A_alias" ]);
  expect_semantic_error "non-matching tag re-export" "lacks a direct root or matching explicit re-export root chain"
    (fun () ->
      let changed_middle = { middle with tags = [ self_native_tag "B_alias" ] } in
      Semantic_check.validate_with_dependencies [ outer; changed_middle; typed_shared ] [ "A_alias" ]);
  expect_semantic_error "logical registration import identity" "root register/import arity mismatch"
    (fun () ->
      let bad_registration = { root_registration "Z_typed_shared" with import_name = "melange.unit.Z_typed_shared" } in
      let bad_main = { typed_main with
        registration_table = [ self_registration "A_typed_main"; bad_registration ] }
      in
      Semantic_check.validate_with_dependencies [ bad_main; typed_shared ] [ "A_typed_main" ]);
  expect_semantic_error "missing dependent root registration" "exactly one typed root registration"
    (fun () -> Semantic_check.validate_with_dependencies
      [ make ~required_globals:[ root "Z_typed_shared" ] "A_typed_main"; typed_shared ] [ "A_typed_main" ]);
  expect_semantic_error "ABI mismatch" "inconsistent nominal root layout"
    (fun () -> Semantic_check.validate_with_dependencies
      [ { typed_main with root_layout = "different-layout" }; typed_shared ] [ "A_typed_main" ]);
  expect_semantic_error "cross-unit closure arity" "closure ABI/arity differs"
    (fun () ->
      let import = { import_module = "Z_typed_shared"; import_name = "add"; export_name = "add";
        function_name = "add"; arity = 1 }
      in
      Semantic_check.validate_with_dependencies
        [ { typed_main with registration_table = self_registration "A_typed_main" :: root_registration "Z_typed_shared" :: [ import ] };
          typed_shared ] [ "A_typed_main" ]);
  expect_semantic_error "duplicate compiler root" "duplicate compiler canonical_root"
    (fun () -> Semantic_check.validate_with_dependencies
      [ typed_main; { typed_shared with canonical_root = typed_main.canonical_root } ] [ "A_typed_main" ]);
  expect_semantic_error "missing native EH declaration" "lacks its one native OCaml exception tag declaration"
    (fun () -> Semantic_check.validate_with_dependencies
      [ typed_main; { typed_shared with tags = [] } ] [ "A_typed_main" ]);
  let owner = "melange.core.wasm.eh" in
  let consumer_tag = { owner; export_name = "Packet"; payload = [ "eqref" ] } in
  let provider_tag = { owner; export_name = "Packet"; payload = [ "i32-not-eqref" ] } in
  expect_semantic_error "native tag payload mismatch" "native tag payload/owner differs"
    (fun () ->
      let consumer = make ~required_globals:[ tag "Z_typed_shared" "Packet" ]
        ~registration_table:[ self_registration "A_typed_main" ] "A_typed_main" in
      let consumer = { consumer with tags = [ self_native_tag "A_typed_main"; consumer_tag ] } in
      let provider = { typed_shared with tags = [ self_native_tag "Z_typed_shared"; provider_tag ] } in
      Semantic_check.validate_with_dependencies [ consumer; provider ] [ "A_typed_main" ]);
  let negative_tag_provider = { typed_shared with tags = [ self_native_tag "Z_typed_shared"; consumer_tag ] } in
  let negative_tag_consumer = make ~required_globals:[ tag "Z_typed_shared" "Packet" ] "A_typed_main" in
  expect_semantic_error "missing imported tag declaration" "lacks imported native tag signature"
    (fun () -> Semantic_check.validate_with_dependencies [ negative_tag_consumer; negative_tag_provider ] [ "A_typed_main" ]);
  Printf.printf "PASS strict CMW codec/root graph/semantic checks (including %d truncation controls)\n" (String.length complete)

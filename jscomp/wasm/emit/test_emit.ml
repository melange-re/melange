open Wasm_emit
open Ast

let passed = ref 0
let failed = ref 0

let check name condition =
  if condition then (
    incr passed;
    Printf.printf "PASS %s\n%!" name)
  else (
    incr failed;
    Printf.eprintf "FAIL %s\n%!" name)

let hex raw =
  let result = Buffer.create (String.length raw * 2) in
  String.iter (fun character -> Buffer.add_string result (Printf.sprintf "%02x" (Char.code character))) raw;
  Buffer.contents result

let equal_bytes name expected actual =
  let actual_hex = hex actual in
  check name (String.equal expected actual_hex);
  if not (String.equal expected actual_hex) then
    Printf.eprintf "  expected: %s\n  actual:   %s\n" expected actual_hex

let expect_error name fragment f =
  match f () with
  | Error message ->
      let found =
        let fragment_length = String.length fragment in
        let rec search offset =
          offset + fragment_length <= String.length message
          && (String.sub message offset fragment_length = fragment || search (offset + 1))
        in
        String.length fragment = 0 || search 0
      in
      check (name ^ " [" ^ String.escaped message ^ "]") found
  | Ok _ -> check (name ^ " unexpectedly accepted") false

let result = function Ok bytes -> bytes | Error message -> failwith message

let answer_module () =
  let builder = Builder.create () in
  let signature = Builder.add_type builder (subtype (Composite_func (func_type [] [ I32 ]))) in
  let answer = Builder.add_function builder signature [ I32_const 42l ] in
  Builder.export_function builder "answer" answer;
  Builder.module_ builder

let test_leb128 () =
  let unsigned_cases =
    [ (0L, "00"); (127L, "7f"); (128L, "8001"); (624485L, "e58e26");
      (4_294_967_295L, "ffffffff0f") ]
  in
  List.iteri
    (fun index (value, expected) ->
      equal_bytes (Printf.sprintf "u32 LEB case %d" index) expected (Encode.unsigned_leb128 ~bits:32 value))
    unsigned_cases;
  let signed_cases =
    [ (0L, "00"); (-1L, "7f"); (63L, "3f"); (64L, "c000"); (-64L, "40");
      (-65L, "bf7f"); (2_147_483_647L, "ffffffff07");
      (-2_147_483_648L, "8080808078");
      (Int64.min_int, "8080808080808080807f");
      (Int64.max_int, "ffffffffffffffffff00") ]
  in
  List.iteri
    (fun index (value, expected) ->
      let bits = if index < 8 then 32 else 64 in
      equal_bytes (Printf.sprintf "signed LEB case %d" index) expected (Encode.signed_leb128 ~bits value))
    signed_cases;
  (match Encode.serialize { (answer_module ()) with functions = [] } with
  | _ -> ());
  check "u32 overflow is rejected"
    (try ignore (Encode.unsigned_leb128 ~bits:32 4_294_967_296L); false with Validate.Invalid _ -> true);
  check "s32 overflow is rejected"
    (try ignore (Encode.signed_leb128 ~bits:32 2_147_483_648L); false with Validate.Invalid _ -> true);
  check "s32 underflow is rejected"
    (try ignore (Encode.signed_leb128 ~bits:32 (-2_147_483_649L)); false with Validate.Invalid _ -> true)

let test_golden () =
  let expected =
    "0061736d010000000107014e016000017f03020100070a0106616e7377657200000a06010400412a0b"
  in
  let module_ = answer_module () in
  let bytes = result (Encode.serialize module_) in
  equal_bytes "minimal answer golden bytes" expected bytes;
  equal_bytes "serialization is deterministic" expected (result (Encode.serialize module_))

let test_negative_ast () =
  let valid = answer_module () in
  let with_body body =
    { valid with functions = List.map (fun function_ -> { function_ with function_body = body }) valid.functions }
  in
  expect_error "negative local index" "local index" (fun () -> Encode.serialize (with_body [ Local_get 0 ]));
  expect_error "bad call index" "function index" (fun () -> Encode.serialize (with_body [ Call (Func_index 99) ]));
  expect_error "declared result mismatch" "operand type mismatch" (fun () -> Encode.serialize (with_body [ F64_const 0L ]));
  expect_error "bad label depth" "label depth" (fun () -> Encode.serialize (with_body [ Br 3 ]));
  expect_error "bad tail result" "tail-call result" (fun () ->
      let void_type = Rec_type [ subtype (Composite_func (func_type [] [])) ] in
      Encode.serialize
        { valid with
          types = valid.types @ [ void_type ];
          functions =
            valid.functions
            @ List.map
                (fun function_ ->
                  { function_ with function_type = Type_index 1; function_body = [ Return_call (Func_index 0) ] })
                valid.functions;
        });
  expect_error "empty rec group" "empty recursive" (fun () ->
      Encode.serialize { valid with types = [ Rec_type [] ] });
  expect_error "invalid UTF-8 export" "UTF-8" (fun () ->
      Encode.serialize
        { valid with exports = [ { export_name = "\xff"; export_desc = Export_func (Func_index 0) } ] });
  expect_error "duplicate export" "duplicate export" (fun () ->
      Encode.serialize { valid with exports = valid.exports @ valid.exports });
  expect_error "body name bound" "debug label" (fun () ->
      Encode.serialize ~limits:{ Validate.default_limits with Validate.max_name_bytes = 1 }
        (with_body [ Debug ("too long", Nop); I32_const 0l ]))

let test_builder_indices () =
  let builder = Builder.create () in
  let void_ = Builder.add_type builder (subtype (Composite_func (func_type [] []))) in
  let i32_ = Builder.add_type builder (subtype (Composite_func (func_type [] [ I32 ]))) in
  let imported = Builder.import_function builder ~module_name:"env" ~name:"f" void_ in
  let defined = Builder.add_function builder i32_ [ I32_const 0l ] in
  Builder.export_function builder "import_alias" imported;
  Builder.export_function builder "defined" defined;
  check "stable function/type indices"
    (imported = Func_index 0 && defined = Func_index 1 && void_ = Type_index 0 && i32_ = Type_index 1);
  check "builder output validates" (match Builder.serialize builder with Ok _ -> true | Error message -> Printf.eprintf "%s\n" message; false);
  check "builder rejects late imports"
    (try ignore (Builder.import_function builder ~module_name:"env" ~name:"late" void_); false with Validate.Invalid _ -> true)

let test_final_eh_golden () =
  let builder = Builder.create () in
  let tag_type =
    Builder.add_type builder (subtype (Composite_func (func_type [] [])))
  in
  let wrapper =
    Builder.add_type builder (subtype (Composite_func (func_type [] [])))
  in
  let exn_result =
    Builder.add_type builder
      (subtype (Composite_func (func_type [] [ nullable Exn ])))
  in
  let tag = Builder.add_tag builder tag_type in
  (* catch_ref yields payload values then exnref, in that order. *)
  ignore
    (Builder.add_function builder wrapper
       [ Block
           ( Block_type exn_result,
             [ Try_table
                 ( Block_empty,
                   [ { catch_tag = tag; catch_label = 0; catch_ref = true } ],
                   [ Return ] );
               Unreachable ] );
         Unreachable ]);
  ignore
    (Builder.add_function builder wrapper
       ~locals:[ None, nullable Exn ]
       [ Block
           ( Block_empty,
             [ Try_table
                 ( Block_empty,
                   [ { catch_tag = tag; catch_label = 0; catch_ref = false } ],
                   [] ) ] );
         Local_get 0; Throw_ref ]);
  let expected =
    "0061736d01000000" ^ "0111034e016000004e016000004e0160000169" ^
    "0303020101" ^ "0d03010000" ^
    "0a23020f0002021f40010100000f0b000b000b1101016902401f40010000000b0b20000a0b"
  in
  equal_bytes "final EH try_table/catch/catch_ref/return/throw_ref golden"
    expected (result (Builder.serialize builder))

let () =
  test_leb128 ();
  test_golden ();
  (* Golden bytes assert both sides of the shortest subtype boundary and
     the operand-free array.len encoding, which accepts a following local.get. *)
  let buffer = Buffer.create 32 in
  Encode.add_subtype buffer (subtype ~final:false (Composite_struct []));
  Encode.add_subtype buffer (subtype ~supertypes:[ Type_index 0 ] (Composite_struct []));
  equal_bytes "non-final and explicit-final subtype prefixes" "50005f004f01005f00"
    (Buffer.contents buffer);
  let builder = Builder.create () in
  let array =
    Builder.add_type builder (subtype (Composite_array { field_label = None; storage = Value I32; mutable_ = true }))
  in
  let result_type = Builder.add_type builder (subtype (Composite_func (func_type [] [ I32 ]))) in
  let entry =
    Builder.add_function builder result_type
      ~locals:[ None, Ref { nullable = true; heap = Type array } ]
      [ I32_const 3l; Array_new_default array; Local_set 0;
        Local_get 0; I32_const 0l; I32_const 9l; Array_set array;
        Local_get 0; Array_len array; Local_get 0; I32_const 0l; Array_get array;
        I32_binary I32_add ]
  in
  Builder.export_function builder "array" entry;
  let array_golden =
    "0061736d01000000" ^ "010c024e015e7f014e016000017f" ^ "03020101" ^
    "0709010561727261790000" ^ "0a230121" ^
    "01016300" ^ "4103fb07002100200041004109fb0e002000fb0f20004100fb0b006a0b"
  in
  equal_bytes "array.new_default/set/operand-free-len/get golden"
    array_golden (result (Builder.serialize builder));
  test_negative_ast ();
  test_final_eh_golden ();
  test_builder_indices ();
  Printf.printf "OCAML TESTS: %d passed, %d failed\n" !passed !failed;
  if !failed <> 0 then exit 1

(* Independent API/validation contracts. This file does not construct bytes by hand. *)
open Wasm_emit
open Ast

let subtype = Ast.subtype
let function_type = Ast.func_type
let nullable_type index = nullable (Type index)
let count = ref 0

let check name condition =
  if condition then (incr count; Printf.printf "PASS contract %s\n%!" name)
  else failwith ("failed writer contract: " ^ name)

let expect_error name fragment construct =
  let message =
    try
      match construct () with
      | Ok _ -> raise (Failure ("accepted rejected writer construct: " ^ name))
      | Error message -> message
    with Validate.Invalid message -> message
  in
  let rec contains offset =
    offset + String.length fragment <= String.length message
    && (String.sub message offset (String.length fragment) = fragment
        || contains (offset + 1))
  in
  if not (String.length fragment = 0 || contains 0) then
    failwith (name ^ ": wrong diagnostic: " ^ message);
  check name true

let defaults_contract () =
  let builder = Builder.create () in
  let node =
    Builder.add_type builder
      (subtype ~final:false
         (Composite_struct
            [ { field_label = Some "next"; storage = Value (nullable_type (Type_index 0)); mutable_ = true };
              { field_label = Some "value"; storage = Value I32; mutable_ = true } ]))
  in
  let array =
    Builder.add_type builder
      (subtype (Composite_array { field_label = Some "item"; storage = Value I32; mutable_ = true }))
  in
  let i32_ = Builder.add_type builder (subtype (Composite_func (function_type [] [ I32 ]))) in
  let _function =
    Builder.add_function builder ~label:"defaults-contract"
      ~locals:[ Some "node", nullable_type node; Some "array", nullable_type array ] i32_
      [ Struct_new_default node; Local_set 0;
        Local_get 0; I32_const 5l; Struct_set (node, 1);
        Local_get 0; Struct_get (node, 0); Ref_is_null; I32_const 100l; I32_binary I32_mul;
        Local_get 0; Ref_as_non_null; Struct_get (node, 1); I32_binary I32_add;
        I32_const 2l; Array_new_default array; Local_set 1;
        Local_get 1; I32_const 0l; I32_const 9l; Array_set array;
        Local_get 1; I32_const 0l; Array_get array; I32_binary I32_add;
        Local_get 1; Array_len array; I32_binary I32_add ]
  in
  match Builder.serialize builder with
  | Ok bytes -> check "defaultable recursive struct/array" (String.length bytes > 12)
  | Error message -> failwith ("defaults-contract rejected: " ^ message)

let validation_contracts () =
  let result_type () =
    let builder = Builder.create () in
    let i32_ = Builder.add_type builder (subtype (Composite_func (function_type [] [ I32 ]))) in
    (builder, i32_)
  in
  let builder, i32_ = result_type () in
  ignore (Builder.add_function builder i32_
    [ Ref_null Func; Ref_as_non_null; Ref_as_non_null; Drop; I32_const 0l ]);
  check "ref.as_non_null on an already non-null reference"
    (match Builder.serialize builder with Ok _ -> true | Error _ -> false);

  let builder, i32_ = result_type () in
  let entry = Builder.reserve_function builder ~label:"recursive" i32_ in
  expect_error "unfinished reserved function" "has no body"
    (fun () -> Builder.serialize builder);
  Builder.define_function builder entry [ Return_call entry ];
  Builder.export_function builder "recursive" entry;
  check "reserve then resolve recursive qualified tail"
    (match Builder.serialize builder with Ok _ -> true | Error _ -> false);

  let builder, i32_ = result_type () in
  expect_error "function references are not eqref" "operand type mismatch"
    (fun () ->
      ignore (Builder.add_function builder i32_ [ Ref_null Func; Ref_null Func; Ref_eq ]);
      Builder.serialize builder);

  let builder, i32_ = result_type () in
  let global = Builder.add_global builder (nullable Func) (Const_ref_null Func) in
  expect_error "immutable global mutation" "immutable global"
    (fun () ->
      ignore (Builder.add_function builder i32_
        [ Ref_null Func; Global_set global; I32_const 0l ]);
      Builder.serialize builder);

  let builder = Builder.create () in
  let required =
    Builder.add_type builder
      (subtype (Composite_array
        { field_label = Some "required"; storage = Value (non_null (Type (Type_index 0)));
          mutable_ = true }))
  in
  let i32_ = Builder.add_type builder (subtype (Composite_func (function_type [] [ I32 ]))) in
  expect_error "non-defaultable aggregate construction" "non-defaultable"
    (fun () ->
      ignore (Builder.add_function builder i32_
        [ I32_const 1l; Array_new_default required ]);
      Builder.serialize builder)

let () = defaults_contract (); validation_contracts (); Printf.printf "CONTRACTS %d passed\n%!" !count

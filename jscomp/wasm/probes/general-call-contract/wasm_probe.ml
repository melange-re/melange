(* Actual core-Wasm call mechanics, not an OCaml lowering or public ABI. *)
open Wasm_emit.Ast

let i32 n = I32_const (Int32.of_int n)
let bin op a b = a @ b @ [ I32_binary op ]
let eq a b = bin I32_eq a b
let add a b = bin I32_add a b

let sum = function
  | [] -> invalid_arg "empty Wasm sum"
  | first :: rest -> List.fold_left add first rest

let if_i32 condition yes no = condition @ [ If (Block_value I32, yes, no) ]
let ref_type index = { nullable = false; heap = Type (Type_index index) }
let typed index = Ref (ref_type index)
let field mutable_ typ = { field_label = None; storage = Value typ; mutable_ }

let subtype composite =
  { type_label = None; final = true; supertypes = []; composite }

let func params results = subtype (Composite_func (func_type params results))
let struct_ fields = subtype (Composite_struct fields)

module Builder = Wasm_emit.Builder

let build () =
  let b = Builder.create () in
  let add_type type_ = ignore (Builder.add_type b type_) in
  (* Signature 0 is the full direct call. Signature 7 carries two extra
     scalars for the count and stage checks, not two extra source arguments. *)
  [
    func (List.init 17 (fun _ -> I32)) [ I32 ];
    func [ I32 ] [ I32 ];
    func [ I32 ] [ I32 ];
    func [] [ I32 ];
    struct_ [ field true I32 ];
    func [ typed 4; I32 ] [ I32 ];
    func (List.init 16 (fun _ -> I32)) [ I32 ];
    func (List.init 19 (fun _ -> I32)) [ I32 ];
    struct_ (List.init 16 (fun _ -> field false I32));
    struct_ (List.init 3 (fun _ -> field false I32));
    func (List.init 3 (fun _ -> I32)) [ I32 ];
    func (List.init 4 (fun _ -> I32)) [ I32 ];
    func [ typed 9; I32 ] [ I32 ];
    func [ Ref { nullable = true; heap = Func }; I32 ] [ I32 ];
  ]
  |> List.iter add_type;
  ignore
    (Builder.add_global b ~mutable_:true
       (Ref { nullable = true; heap = Type (Type_index 8) })
       (Const_ref_null (Type (Type_index 8))));
  ignore
    (Builder.add_global b ~mutable_:true
       (Ref { nullable = true; heap = Type (Type_index 9) })
       (Const_ref_null (Type (Type_index 9))));
  let define name type_ ?(locals = []) body =
    Builder.add_function b ~label:name ~locals (Type_index type_) body
  in
  let range count = List.init count (fun n -> [ Local_get n ]) in
  let arity17 = define "source_arity17" 0 (range 17 |> sum) in
  let recursive_function =
    Builder.reserve_function b ~label:"recursive_decrement"
      ~locals:[ (None, I32) ]
      (Type_index 1)
  in
  Builder.define_function b recursive_function
    (if_i32
       (eq [ Local_get 0 ] [ i32 0 ])
       [ i32 0 ]
       (add
          [ i32 1 ]
          (bin I32_sub [ Local_get 0 ] [ i32 1 ]
          @ [ Ref_func recursive_function; Call_ref (Type_index 1) ])));
  let recurse = recursive_function in
  let branch =
    define "paired_branches" 1
      (if_i32 (bin I32_lt_s [ Local_get 0 ] [ i32 100 ]) [ i32 5 ] [ i32 7 ])
  in
  let zero = define "zero_activation" 3 [ i32 0 ] in
  let unit = define "unit_activation" 1 ~locals:[ (None, I32) ] [ i32 17 ] in
  let increment =
    define "increment_shared_cell" 5
      ~locals:[ (None, typed 4); (None, I32) ]
      (Local_get 0
       :: add [ Local_get 0; Struct_get (Type_index 4, 0) ] [ Local_get 1 ]
      @ [
          Struct_set (Type_index 4, 0); Local_get 0; Struct_get (Type_index 4, 0);
        ])
  in
  let captures =
    define "capture_twice" 3
      ~locals:[ (None, typed 4) ]
      ([ i32 3; Struct_new (Type_index 4); Local_set 0 ]
      @ bin I32_add
          (bin I32_mul
             [ Local_get 0; i32 4; Ref_func increment; Call_ref (Type_index 5) ]
             [ i32 1000 ])
          [ Local_get 0; i32 10; Ref_func increment; Call_ref (Type_index 5) ])
  in
  let partial_16 =
    define "partial_16" 6
      (List.concat (range 16)
      @ [ Struct_new (Type_index 8); Global_set (Global_index 0); i32 16 ])
  in
  let resume_1 =
    let capture index =
      [
        Global_get (Global_index 0);
        Ref_cast (ref_type 8);
        Struct_get (Type_index 8, index);
      ]
    in
    define "resume_1" 1 ([ Local_get 0 ] :: List.init 16 capture |> sum)
  in
  let curried =
    define "curried_3" 10
      ~locals:[ (None, I32) ]
      ((range 3 |> sum)
      @ [ Local_set 3 ]
      @ List.concat (range 3)
      @ [ Struct_new (Type_index 9); Global_set (Global_index 1); Local_get 3 ]
      )
  in
  let curried_resume =
    let capture index =
      [
        Global_get (Global_index 1);
        Ref_cast (ref_type 9);
        Struct_get (Type_index 9, index);
      ]
    in
    define "curried_resume" 1 ([ Local_get 0 ] :: List.init 3 capture |> sum)
  in
  let identity = define "identity" 1 [ Local_get 0 ] in
  let overapply =
    define "overapply" 11
      (add
         (range 3 |> sum)
         [ Local_get 3; Ref_func identity; Call_ref (Type_index 1) ])
  in
  let checked_arity17 =
    define "checked_arity17" 7
      (if_i32
         (eq [ Local_get 17 ] [ i32 17 ])
         (if_i32
            (eq [ Local_get 18 ] [ i32 0 ])
            (List.concat (range 17)
            @ [ Ref_func arity17; Call_ref (Type_index 0) ])
            [ Unreachable ])
         [ Unreachable ])
  in
  let wrong_count =
    define "wrong_count" 3
      (List.concat (List.init 17 (fun i -> [ i32 (i + 1) ]))
      @ [ i32 16; i32 0; Ref_func checked_arity17; Call_ref (Type_index 7) ])
  in
  let wrong_stage =
    define "wrong_stage" 3
      (List.concat (List.init 17 (fun i -> [ i32 (i + 1) ]))
      @ [ i32 17; i32 1; Ref_func checked_arity17; Call_ref (Type_index 7) ])
  in
  let wrong_width =
    define "wrong_width" 3
      [
        i32 4;
        Ref_func zero;
        Ref_cast { nullable = false; heap = Type (Type_index 1) };
        Call_ref (Type_index 1);
      ]
  in
  let wrong_continuation =
    define "wrong_continuation" 3
      [ i32 17; Ref_func resume_1; Call_ref (Type_index 1) ]
  in
  let wrong_mutation =
    define "wrong_mutation" 3
      [
        i32 1;
        i32 2;
        i32 3;
        Ref_func curried;
        Call_ref (Type_index 10);
        Drop;
        Global_get (Global_index 1);
        Ref_cast (ref_type 4);
        i32 99;
        Struct_set (Type_index 4, 0);
        i32 0;
      ]
  in
  let default_optional =
    define "default_optional" 11
      (add [ Local_get 0 ]
         (add
            (if_i32 [ Local_get 1 ] [ Local_get 2 ]
               (add [ Local_get 0 ] [ i32 9 ]))
            [ Local_get 3 ]))
  in
  let default_absent =
    define "default_absent" 3
      [
        i32 3;
        i32 0;
        i32 0;
        i32 5;
        Ref_func default_optional;
        Call_ref (Type_index 11);
      ]
  in
  let default_present =
    define "default_present" 3
      [
        i32 3;
        i32 1;
        i32 8;
        i32 5;
        Ref_func default_optional;
        Call_ref (Type_index 11);
      ]
  in
  (* Label resolution is deliberately performed in this hand-built caller.
     Wasm carries positional types, not source labels or optional defaults. *)
  let labelled_values =
    define "labelled_values" 10
      (add [ Local_get 0 ]
         (add
            (bin I32_mul [ Local_get 1 ] [ i32 10 ])
            (bin I32_mul [ Local_get 2 ] [ i32 100 ])))
  in
  let label_rewrite =
    define "label_rewrite" 3
      [
        i32 2; i32 1; i32 5; Ref_func labelled_values; Call_ref (Type_index 10);
      ]
  in
  let apply_default_later =
    let captured index = [ Local_get 0; Struct_get (Type_index 9, index) ] in
    define "apply_default_later" 12
      (List.concat (List.init 3 captured)
      @ [ Local_get 1; Ref_func default_optional; Call_ref (Type_index 11) ])
  in
  let label_staged =
    define "label_staged" 3
      ~locals:[ (None, typed 9) ]
      [
        i32 3;
        i32 1;
        i32 9;
        Struct_new (Type_index 9);
        Local_set 0;
        Local_get 0;
        i32 5;
        Ref_func apply_default_later;
        Call_ref (Type_index 12);
      ]
  in
  let optional_presence =
    define "optional_presence" 13
      (if_i32
         [ Local_get 0; Ref_is_null ]
         [ Local_get 1 ]
         [
           Local_get 1;
           Local_get 0;
           Ref_cast (ref_type 1);
           Call_ref (Type_index 1);
         ])
  in
  let optional_absent =
    define "optional_absent" 3
      [
        Ref_null Func;
        i32 17;
        Ref_func optional_presence;
        Call_ref (Type_index 13);
      ]
  in
  let optional_present =
    define "optional_present" 3
      [
        Ref_func branch;
        i32 17;
        Ref_func optional_presence;
        Call_ref (Type_index 13);
      ]
  in
  let default_staged_absent =
    define "default_staged_absent" 3
      ~locals:[ (None, typed 9) ]
      [
        i32 3;
        i32 0;
        i32 0;
        Struct_new (Type_index 9);
        Local_set 0;
        Local_get 0;
        i32 5;
        Ref_func apply_default_later;
        Call_ref (Type_index 12);
      ]
  in
  let full_17 =
    define "full_17" 3
      (List.concat (List.init 17 (fun i -> [ i32 (i + 1) ]))
      @ [ i32 17; i32 0; Ref_func checked_arity17; Call_ref (Type_index 7) ])
  in
  let uncurried =
    define "uncurried_17" 0
      (List.concat (range 17) @ [ Ref_func arity17; Call_ref (Type_index 0) ])
  in
  let observe_recurse =
    define "observe_recurse" 3
      [ i32 17; Ref_func recurse; Call_ref (Type_index 1) ]
  in
  let observe_branch =
    define "observe_branch" 3
      [ i32 17; Ref_func branch; Call_ref (Type_index 1) ]
  in
  let observe_other_branch =
    define "observe_other_branch" 3
      [ i32 101; Ref_func branch; Call_ref (Type_index 1) ]
  in
  let observe_unit =
    define "observe_unit" 3 [ i32 0; Ref_func unit; Call_ref (Type_index 1) ]
  in
  List.iter
    (fun (name, index) -> Builder.export_function b name index)
    [
      ("full_17", full_17);
      ("uncurried_17", uncurried);
      ("partial_16", partial_16);
      ("resume_1", resume_1);
      ("curried_3", curried);
      ("curried_resume", curried_resume);
      ("overapply", overapply);
      ("capture_twice", captures);
      ("recurse_input", recurse);
      ("recurse", observe_recurse);
      ("branch_low", observe_branch);
      ("branch_high", observe_other_branch);
      ("zero", zero);
      ("unit", observe_unit);
      ("default_absent", default_absent);
      ("default_present", default_present);
      ("label_rewrite", label_rewrite);
      ("label_staged", label_staged);
      ("default_staged_absent", default_staged_absent);
      ("optional_absent", optional_absent);
      ("optional_present", optional_present);
      ("wrong_count", wrong_count);
      ("wrong_stage", wrong_stage);
      ("wrong_width", wrong_width);
      ("wrong_continuation", wrong_continuation);
      ("wrong_mutation", wrong_mutation);
    ];
  b

let () =
  if Array.length Sys.argv <> 2 then invalid_arg "wasm_probe output.wasm";
  let builder = build () in
  let module_ = Builder.module_ builder in
  (match Wasm_emit.Validate.validate module_ with
  | Ok () -> ()
  | Error message -> invalid_arg message);
  let bytes = Wasm_emit.Builder.serialize_exn builder in
  let output = open_out_bin Sys.argv.(1) in
  output_string output bytes;
  close_out output;
  Printf.printf "actual-core-wasm types=%d functions=%d exports=%d imports=%d\n"
    (List.length module_.types)
    (List.length module_.functions)
    (List.length module_.exports)
    (List.length module_.imports)

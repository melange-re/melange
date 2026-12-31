(* Acceptance fixtures are made solely through the public writer API.
   The older gen_fixtures.ml candidate is deliberately not imported. *)
open Wasm_emit
open Ast

type core = {
  node : type_index;
  unary : type_index;
  derived : type_index;
  array : type_index;
  tail_apply : type_index;
  tag : type_index;
  throw_ : type_index;
  binary_f64 : type_index;
}

let field ?(mutable_ = false) name storage =
  { field_label = Some name; storage; mutable_ }

let add_core builder =
  let node_fields () =
    [ field ~mutable_:true "next" (Value (nullable (Type (Type_index 0))));
      field ~mutable_:true "value" (Value I32) ]
  in
  let indexes =
    Builder.add_rec_group builder
      [ subtype ~final:false ~label:"node" (Composite_struct (node_fields ()));
        subtype ~label:"unary" (Composite_func (func_type [ I32 ] [ I32 ])) ]
  in
  match indexes with
  | [ node; unary ] ->
      let derived =
        Builder.add_type builder
          (subtype ~supertypes:[ node ] ~label:"derived"
             (Composite_struct (node_fields () @ [ field "extra" (Value I32) ])))
      in
      let array =
        Builder.add_type builder
          (subtype ~label:"i32-array"
             (Composite_array (field ~mutable_:true "item" (Value I32))))
      in
      let tail_apply =
        Builder.add_type builder
          (subtype ~label:"tail-apply"
             (Composite_func (func_type [ nullable (Type unary); I32 ] [ I32 ])))
      in
      let tag =
        Builder.add_type builder
          (subtype ~label:"exception-payload"
             (Composite_func (func_type [ I32; nullable Any ] [])))
      in
      let binary_f64 =
        Builder.add_type builder
          (subtype (Composite_func (func_type [ F64; F64 ] [ F64 ])))
      in
      let add_throw_type =
      Builder.add_type builder
        (subtype ~label:"payload-operation" (Composite_func (func_type [ nullable Any ] [ I32 ])))
    in
    { node; unary; derived; array; tail_apply; tag; throw_ = add_throw_type; binary_f64 }
  | _ -> invalid_arg "Builder.add_rec_group returned the wrong number of indices"

let make_gc_function builder types global =
  Builder.add_function builder ~label:"gc-work" types.unary
    ~locals:[ Some "cycle", nullable (Type types.node);
              Some "items", nullable (Type types.array) ]
    [ (* Explicit recursive cycle, mutation, and a shared typed global. *)
      Ref_null (Type types.node); Local_get 0; Struct_new types.node; Local_set 1;
      Local_get 1; Local_get 1; Struct_set (types.node, 0);
      Local_get 1; Global_set global;
      Local_get 1; Local_get 1; Struct_get (types.node, 0); Ref_eq;
      I32_const 1000l; I32_binary I32_mul;
      Local_get 1; Struct_get (types.node, 1); I32_binary I32_add;
      (* nullable defaults and array mutation *)
      Struct_new_default types.node; Struct_get (types.node, 0); Ref_is_null;
      I32_binary I32_add;
      I32_const 3l; Array_new_default types.array; Local_set 2;
      Local_get 2; I32_const 0l; I32_const 9l; Array_set types.array;
      Local_get 2; I32_const 0l; Array_get types.array; I32_binary I32_add;
      Local_get 2; Array_len types.array; I32_binary I32_add;
      (* a declared, mutable-field-compatible struct subtype *)
      Ref_null (Type types.node); I32_const 2l; I32_const 7l;
      Struct_new types.derived; Struct_get (types.node, 1); I32_binary I32_add;
      (* current GC ref.test/ref.cast opcodes and signed i31 extraction *)
      I32_const (-123l); Ref_i31; I31_get true; I32_binary I32_add;
      Local_get 1; Ref_test { nullable = false; heap = Type types.node };
      I32_binary I32_add;
      Local_get 1; Ref_cast { nullable = false; heap = Type types.node };
      Struct_get (types.node, 1); I32_binary I32_add ]

let populate_module_b () =
  let builder = Builder.create () in
  let types = add_core builder in
  let i64_ =
    Builder.add_type builder (subtype (Composite_func (func_type [] [ I64 ])))
  in
  let identity = Builder.add_function builder ~label:"identity" types.unary [ Local_get 0 ] in
  let shared_table =
    Builder.add_table builder ~label:"shared-table" ~min:1L ~max:1L
      { nullable = true; heap = Func }
  in
  let shared_global =
    Builder.add_global builder ~label:"shared-cycle" ~mutable_:true
      (nullable (Type types.node)) (Const_ref_null (Type types.node))
  in
  let shared_function =
    Builder.add_global builder ~label:"shared-function"
      (nullable (Type types.unary)) (Const_ref_func identity)
  in
  let packet = Builder.add_tag builder ~label:"native-packet" types.tag in
  let even = Builder.reserve_function builder ~label:"even" types.unary in
  let deep = Builder.reserve_function builder ~label:"deep-tail" types.unary in
  let tail_apply =
    Builder.add_function builder ~label:"tail-ref" types.tail_apply
      [ Local_get 1; Local_get 0; Return_call_ref types.unary ]
  in
  let call_ref =
    Builder.add_function builder ~label:"call-ref" types.unary
      ~locals:[ Some "callback", nullable (Type types.unary) ]
      [ Ref_func identity; Local_set 1;
        Local_get 0; Local_get 1; Call_ref types.unary ]
  in
  let direct_tail =
    Builder.add_function builder ~label:"direct-tail" types.unary
      [ Local_get 0; Return_call deep ]
  in
  Builder.define_function builder even
    [ Local_get 0; I32_unary I32_eqz;
      If (Block_value I32, [ I32_const 1l ],
          [ Local_get 0; I32_const 1l; I32_binary I32_sub; Return_call even ]) ];
  Builder.define_function builder deep
    [ Local_get 0; I32_unary I32_eqz;
      If (Block_value I32, [ I32_const 1l ],
          [ Local_get 0; I32_const 1l; I32_binary I32_sub; Return_call deep ]) ];
  let gc_work = make_gc_function builder types shared_global in
  let node_value =
    Builder.add_function builder ~label:"node-value" types.unary
      [ Ref_null (Type types.node); Local_get 0; Struct_new types.node;
        Struct_get (types.node, 1) ]
  in
  let sum_loop =
    Builder.add_function builder ~label:"sum-loop" types.unary
      ~locals:[ Some "i", I32; Some "total", I32 ]
      [ I32_const 1l; Local_set 1;
        Block (Block_empty,
          [ Loop (Block_empty,
              [ Local_get 1; Local_get 0; I32_binary I32_gt_u; Br_if 1;
                Local_get 2; Local_get 1; I32_binary I32_add; Local_set 2;
                Local_get 1; I32_const 1l; I32_binary I32_add; Local_set 1;
                Br 0 ]) ]);
        Local_get 2 ]
  in
  let throw =
    Builder.add_function builder ~label:"throw" types.throw_
      [ I32_const 222l; Local_get 0; Throw packet ]
  in
  let f64 =
    Builder.add_function builder ~label:"f64" types.binary_f64
      [ Local_get 0; Local_get 1; F64_binary F64_mul;
        Local_get 0; Local_get 1; F64_binary F64_add; F64_binary F64_add ]
  in
  let i64 =
    Builder.add_function builder ~label:"i64" i64_
      [ I64_const Int64.min_int; I64_unary I64_clz;
        I64_const 17L; I64_binary I64_and ]
  in
  let defaults =
    Builder.add_function builder ~label:"array-defaults" types.unary
      ~locals:[ Some "items", nullable (Type types.array) ]
      [ Local_get 0; Array_new_default types.array; Local_set 1;
        Local_get 1; I32_const 0l; I32_const 42l; Array_set types.array;
        Local_get 1; Array_len types.array;
        Local_get 1; I32_const 0l; Array_get types.array; I32_binary I32_add ]
  in
  Builder.export_table builder "callbacks" shared_table;
  Builder.export_global builder "cycle" shared_global;
  Builder.export_global builder "functionAlias" shared_function;
  Builder.export_tag builder "Packet" packet;
  Builder.export_function builder "identity" identity;
  List.iter (fun (name, index) -> Builder.export_function builder name index)
    [ "even", even; "deepTail", deep; "tailRef", tail_apply; "callRef", call_ref;
      "directTail", direct_tail; "gcWork", gc_work; "nodeValue", node_value; "sumLoop", sum_loop;
      "throw", throw; "f64", f64; "i64", i64; "defaults", defaults ];
  builder

let populate_module_a () =
  let builder = Builder.create () in
  let types = add_core builder in
  let identity = Builder.import_function builder ~module_name:"acceptance.b" ~name:"identity" types.unary in
  let throw = Builder.import_function builder ~module_name:"acceptance.b" ~name:"throw" types.throw_ in
  let shared_global =
    Builder.import_global builder ~module_name:"acceptance.b" ~name:"cycle"
      { global_value = nullable (Type types.node); global_mutable = true }
  in
  let function_alias =
    Builder.import_global builder ~module_name:"acceptance.b" ~name:"functionAlias"
      { global_value = nullable (Type types.unary); global_mutable = false }
  in
  let callbacks =
    Builder.import_table builder ~module_name:"acceptance.b" ~name:"callbacks"
      { table_limits = { min = 1L; max = Some 1L };
        table_element = { nullable = true; heap = Func } }
  in
  let packet = Builder.import_tag builder ~module_name:"acceptance.b" ~name:"Packet" types.tag in
  let catch_result =
    Builder.add_type builder
      (subtype (Composite_func (func_type [] [ I32; nullable Any ])))
  in
  let even = Builder.import_function builder ~module_name:"acceptance.b" ~name:"even" types.unary in
  let catch_ref_result =
    Builder.add_type builder
      (subtype (Composite_func (func_type [] [ I32; nullable Any; nullable Exn ])))
  in
  let odd = Builder.reserve_function builder ~label:"odd" types.unary in
  (* Catch destinations are the enclosing result block, not an inner try_frame.
     For catch_ref, [Throw_ref] consumes exactly the same exception object. *)
  let catch =
    Builder.add_function builder ~label:"catch-payload" types.throw_
      [ Block (Block_value I32,
          [ Block (Block_type catch_result,
              [ Try_table
                  ( Block_empty,
                    [ { catch_tag = packet; catch_label = 0; catch_ref = false } ],
                    [ Local_get 0; Call throw; Drop ] );
                Unreachable ]);
            Drop ]) ]
  in
  let rethrow =
    Builder.add_function builder ~label:"rethrow" types.throw_
      ~locals:[ Some "exception", nullable Exn ]
      [ Block (Block_value (nullable Exn),
          [ Block (Block_type catch_ref_result,
              [ Try_table
                  ( Block_empty,
                    [ { catch_tag = packet; catch_label = 0; catch_ref = true } ],
                    [ Local_get 0; Call throw; Drop ] );
                Unreachable ]);
            Local_set 1; Drop; Drop; Local_get 1; Throw_ref ]);
        Unreachable ]
  in
  let shared_cycle =
    Builder.add_function builder ~label:"shared-cycle" types.unary
      [ Global_get shared_global; Global_get shared_global;
        Ref_as_non_null; Struct_get (types.node, 0); Ref_eq ]
  in
  let call_ref =
    Builder.add_function builder ~label:"cross-call-ref" types.unary
      [ Local_get 0; Ref_func identity; Call_ref types.unary ]
  in
  let predicate = Builder.add_type builder (subtype (Composite_func (func_type [] [ I32 ]))) in
  let same_alias =
    Builder.add_function builder ~label:"call-function-alias" predicate
      [ I32_const 171l; Global_get function_alias; Call_ref types.unary ]
  in
  Builder.define_function builder odd
    [ Local_get 0; I32_unary I32_eqz;
      If (Block_value I32, [ I32_const 0l ],
          [ Local_get 0; I32_const 1l; I32_binary I32_sub; Return_call even ]) ];
  List.iter (fun (name, index) -> Builder.export_function builder name index)
    [ "odd", odd; "catch", catch; "rethrow", rethrow;
      "sharedCycle", shared_cycle; "callRef", call_ref; "callAlias", same_alias ];
  Builder.export_global builder "cycleAlias" shared_global;
  Builder.export_global builder "functionAlias" function_alias;
  Builder.export_table builder "callbacksAlias" callbacks;
  Builder.export_tag builder "PacketAlias" packet;
  builder

let write path bytes =
  let channel = open_out_bin path in
  Fun.protect ~finally:(fun () -> close_out channel)
    (fun () -> output_string channel bytes)

let () =
  if Array.length Sys.argv <> 3 then invalid_arg "writer_acceptance UNIT_B.wasm UNIT_A.wasm";
  List.iter
    (fun (label, builder, path) ->
      match Builder.serialize builder with
      | Error message -> failwith (label ^ ": " ^ message)
      | Ok bytes ->
          write path bytes;
          (* No supplied .wasm files are read: both outputs come from Builder. *)
          Printf.printf "WRITER-GENERATED %s bytes=%d deterministic=%b\n%!"
            path (String.length bytes) (Builder.serialize builder = Ok bytes))
    [ "B", populate_module_b (), Sys.argv.(1);
      "A", populate_module_a (), Sys.argv.(2) ]

open Melange_compiler_libs

module Cmi_type = Cmi_type
module Unit_info = Melange_wasm_unit_info
open Melange_wasm_capture
open Wasm_emit
open Ast

module I = Melange_wasm_unit_info

type error = { location : Location.t; message : string }

type global_binding = { global_index : global_index; register : func_index; initialize : func_index }

type binding =
  | Local of int
  | Cell of int
  | Captured of { slot : int; capture : int }
  | Global of global_index
  | Exception of { value : int; exnref : int }

type frame = {
  local_base : int;
  mutable bindings : binding Ident.Map.t;
  mutable next_value : int;
  mutable next_exn : int;
  mutable next_i32 : int;
  mutable module_root : bool;
  jumps : (int * tag_index) list;
  recursive_self : Ident.t option;
}

type pending_metadata = {
  mutable functions : (int * int) Ident.Map.t;
  mutable kinds : [ `Block | `Closure | `Integer ] Ident.Map.t;
  mutable imported_exceptions : (int * string) Ident.Map.t;
}

type context = {
  builder : Builder.t;
  module_ident : Ident.t;
  block_type : type_index;
  closure_type : type_index;
  argument_array_type : type_index;
  capture_array_type : type_index;
  call_type : type_index;
  exn_result_type : type_index;
  control_result_type : type_index;
  control_tag_type : type_index;
  exception_tag : tag_index;
  root : global_index;
  registration_flag : global_index;
  initialization_flag : global_index;
  mutable globals : global_binding Ident.Map.t;
  metadata : pending_metadata;
  language_types : Language_type.t;
}

let max_arity = 16
let max_fields = 16
let value_locals = 96
let exn_locals = 16
let i32_locals = 24
let eqref = nullable Eq
let unit = [ I32_const 0l; Ref_i31 ]


let field name ?(mutable_ = true) storage = { field_label = Some name; storage; mutable_ }
let value_field name = field name (Value eqref)
let signature_type results = List.rev_append (List.init max_arity (fun _ -> eqref)) results
let read global_index = [ Global_get global_index ]

let unsupported ?(location = Location.none) message =
  (Error { location; message } : (_, error) result)
let local_name id = Ident.unique_name id
let unit_name id = Ident.name id
let import_namespace id = "melange.unit." ^ unit_name id
let register_name id = "register_" ^ unit_name id
let canonical_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor"
let canonical_global_name id =
  if not (Ident.persistent id) then invalid_arg "non-persistent Lambda module root cannot be a global unit root";
  (* The private Lambda global symbol uses the captured [name!] convention;
     this is deliberately distinct from the plain CMI unit name. *)
  let name = Ident.unique_toplevel_name id in
  if String.ends_with ~suffix:"!" name then name else name ^ "!"
let call_convention = "CMW.call.ml-closure.v2:16-eqref-arguments,closure-block,exact-runtime-arity"
let integer_representation = "signed-i31; arithmetic follows bounded i31 wrapping; larger OCaml integer constants rejected"

let fresh_value frame =
  if frame.next_value >= value_locals then
    raise (Invalid_argument "lowering local budget exhausted (96 value locals)");
  let index = frame.next_value in
  frame.next_value <- index + 1;
  frame.local_base + index
let fresh_exn frame =
  if frame.next_exn >= exn_locals then
    raise (Invalid_argument "lowering exception local budget exhausted (16)");
  let index = frame.next_exn in
  frame.next_exn <- index + 1;
  frame.local_base + value_locals + index
let fresh_i32 frame () =
  if frame.next_i32 >= i32_locals then raise (Invalid_argument "static control local budget exhausted (24)");
  let index = frame.next_i32 in
  frame.next_i32 <- index + 1;
  frame.local_base + value_locals + exn_locals + index
let function_locals () =
  List.init value_locals (fun index -> (Some (Printf.sprintf "v%d" index), eqref))
  @ List.init exn_locals (fun index ->
        (Some (Printf.sprintf "exn%d" index), nullable Exn))
  @ List.init i32_locals (fun index -> (Some (Printf.sprintf "control%d" index), I32))

let new_frame ?(local_base = 0) ?(jumps = []) ?(recursive_self = None) bindings =
  { local_base; bindings; next_value = 0; next_exn = 0; next_i32 = 0; module_root = false; jumps; recursive_self }

let named_fields prefix =
  List.init max_fields (fun index -> value_field (Printf.sprintf "%s%d" prefix index))

let add_core_types builder =
  let call_param = Type (Type_index 1) in
  match
    Builder.add_rec_group builder
      [ subtype ~label:"ML-call"
          (Composite_func
             (func_type (List.init max_arity (fun _ -> eqref) @ [ nullable call_param ]) [ eqref ]));
        subtype ~label:"ML-closure"
          (Composite_struct
             [ field "code" (Value (nullable (Type (Type_index 0))));
               field "arity" (Value I32);
               field "supplied" (Value I32);
               field "arguments" (Value (nullable (Type (Type_index 3))));
               field "captures" (Value (nullable (Type (Type_index 4)))) ]);
        subtype ~label:"ML-block"
          (Composite_struct
             (field "tag" (Value I32) :: field "length" (Value I32) :: named_fields "value"));
        subtype ~label:"ML-closure-arguments" (Composite_array (field "argument" (Value eqref)));
        subtype ~label:"ML-closure-captures" (Composite_array (field "capture" (Value eqref)));
      ]
  with
  | [ call_type; closure_type; block_type; argument_array_type; capture_array_type ] ->
      let exn_result_type =
        Builder.add_type builder
          (subtype ~label:"ML-exception-catch" (Composite_func (func_type [] [ eqref; nullable Exn ])))
      in
      let control_result_type =
        Builder.add_type builder
          (subtype ~label:"ML-control-catch"
             (Composite_func (func_type [] (List.init max_fields (fun _ -> eqref)))))
      in
      (call_type, closure_type, block_type, argument_array_type, capture_array_type,
       exn_result_type, control_result_type)
  | _ -> assert false

let add_types context =
  let registration_type =
    Builder.add_type context.builder
       (subtype ~label:"registration" (Composite_func (func_type [ non_null (Type context.block_type) ] [])))
  in
  let initialize_type =
    Builder.add_type context.builder
      (subtype ~label:"initialize" (Composite_func (func_type [] [])))
  in
  let main_type =
    Builder.add_type context.builder
      (subtype ~label:"main" (Composite_func (func_type [] [ eqref ])))
  in
  let exception_type =
    Builder.add_type context.builder
      (subtype ~label:"canonical-ML-exception" (Composite_func (func_type [ eqref ] [])))
  in
  let control_type =
    Builder.add_type context.builder
      (subtype ~label:"private-static-control"
         (Composite_func (func_type (List.init max_fields (fun _ -> eqref)) [])))
  in
  (registration_type, initialize_type, main_type, exception_type, control_type)

let const_int_value ?location n =
  if n < -1_073_741_824 || n > 1_073_741_823 then
    unsupported ?location (Printf.sprintf "OCaml integer constant %d is outside signed-i31" n)
  else Ok [ I32_const (Int32.of_int n); Ref_i31 ]

let unbox value = value @ [ Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true ]
let box value = value @ [ Ref_i31 ]

module Compile = struct
  exception Unsupported of error

  let fail ?(location = Location.none) message = raise (Unsupported { location; message })

  let expect_arity location expected args =
    if List.length args <> expected then
      fail ~location (Printf.sprintf "primitive expects %d arguments, got %d" expected (List.length args))

  let rec constant location = function
    | Lambda.Const_int (n, _) -> (
        match const_int_value ~location n with Ok value -> value | Error error -> raise (Unsupported error))
    | Lambda.Const_char n -> [ I32_const (Int32.of_int (Char.code n)); Ref_i31 ]
    | Lambda.Const_block (tag, _, fields) ->
        if List.length fields > max_fields then fail ~location "constant block exceeds 16 fields";
        [ I32_const (Int32.of_int tag); I32_const (Int32.of_int (List.length fields)) ]
        @ List.concat_map (constant location) fields
        @ List.concat (List.init (max_fields - List.length fields) (fun _ -> unit))
        @ [ Struct_new (Type_index 2) ]
    | Lambda.Const_float _ | Lambda.Const_float_array _ ->
        fail ~location "floating-point values are not in the bounded integer/GC slice"
    | Lambda.Const_int32 _ | Lambda.Const_int64 _ | Lambda.Const_nativeint _ ->
        fail ~location "boxed integers are not in the bounded integer/GC slice"
    | Lambda.Const_immstring _ ->
        fail ~location "string values are not in the bounded integer/GC slice; only constructor names as opaque identities are supported"

  let condition compile frame expression =
    let temporary = fresh_value frame in
    compile frame expression
    @ [ Local_tee temporary; Ref_test { nullable = false; heap = I31 } ]
    @ [ If (Block_value I32,
            [ Local_get temporary; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true ],
            [ I32_const 1l ]) ]

  let inspect_block context = [ Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type } ]

  let rec emit_function context outer metadata_id (definition : Lambda.lfunction) =
    if definition.attr.stub then fail ~location:(Debuginfo.Scoped_location.to_location definition.loc) "stub functions are unsupported";
    let arity = List.length definition.params in
    if arity > max_arity then fail "function arity exceeds the private 16-argument convention";
    (match metadata_id with
    | None -> ()
    | Some id -> context.metadata.functions <- Ident.Map.add id (arity, max_arity) context.metadata.functions);
    let free =
      Lambda.free_variables definition.body |> Ident.Set.elements
      |> List.filter (fun free_id -> Ident.Map.mem free_id outer.bindings)
      |> List.sort (fun a b -> Stdlib.compare (local_name a) (local_name b))
    in
    if List.length free > max_fields then fail "closure capture exceeds 16 fields";
    let parameters = List.mapi (fun index (id, _) -> id, max_arity + 1 + index) definition.params in
    let bindings =
      List.fold_left (fun map (id, slot) -> Ident.Map.add id (Local slot) map) Ident.Map.empty parameters
    in
    let bindings =
      List.fold_left
        (fun bindings (slot, captured) ->
          Ident.Map.add captured (Captured { slot; capture = max_arity }) bindings)
        bindings (List.mapi (fun index captured -> index, captured) free)
    in
    let frame = new_frame ~local_base:(max_arity + 1) ~recursive_self:metadata_id bindings in
    frame.next_value <- arity;
    let body = compile ~tail:true context frame definition.body in
    let prepare supplied =
      List.concat
        (List.mapi
           (fun index (_, parameter) ->
             if index < supplied then
               typed_closure context max_arity
               @ [ Struct_get (context.closure_type, 3); Ref_as_non_null;
                   I32_const (Int32.of_int index); Array_get context.argument_array_type; Local_set parameter ]
             else [ Local_get (index - supplied); Local_set parameter ])
           parameters)
    in
    let rec dispatch supplied =
      if supplied > arity then [ Unreachable ]
      else
        typed_closure context max_arity
        @ [ Struct_get (context.closure_type, 2);
            I32_const (Int32.of_int supplied); I32_binary I32_eq;
            If (Block_empty, prepare supplied @ body @ [ Return ], dispatch (supplied + 1)) ]
    in
    let body =
      typed_closure context max_arity
      @ [ Struct_get (context.closure_type, 1);
          I32_const (Int32.of_int arity); I32_binary I32_ne;
          If (Block_empty, [ Unreachable ], []) ]
      @ dispatch 0
      @ [ Unreachable ]
    in
    let code =
      Builder.add_function context.builder
        ~label:(match metadata_id with
                | Some id -> "lambda:" ^ local_name id
                | None -> (match definition.params with (param, _) :: _ -> "lambda:" ^ local_name param | [] -> "lambda:anonymous"))
        context.call_type ~locals:(function_locals ()) body
    in
    (code, free)

  and typed_closure context local =
    [ Local_get local; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.closure_type } ]

  and closure_remaining context local =
    typed_closure context local
    @ [ Struct_get (context.closure_type, 1) ]
    @ typed_closure context local
    @ [ Struct_get (context.closure_type, 2); I32_binary I32_sub ]

  and check_typed_closure context local expected_remaining =
    typed_closure context local
    @ [ Struct_get (context.closure_type, 1);
        I32_const (Int32.of_int max_arity); I32_binary I32_gt_u;
        If (Block_empty, [ Unreachable ], []) ]
    @ typed_closure context local
    @ [ Struct_get (context.closure_type, 2) ]
    @ typed_closure context local
    @ [ Struct_get (context.closure_type, 1); I32_binary I32_gt_u;
        If (Block_empty, [ Unreachable ], []) ]
    @ (match expected_remaining with
      | None -> []
      | Some expected -> closure_remaining context local
                         @ [ I32_const (Int32.of_int expected); I32_binary I32_ne;
                             If (Block_empty, [ Unreachable ], []) ])

  and invoke ?(tail = false) context closure offset supplied expected_remaining =
    let checked = typed_closure context closure in
    check_typed_closure context closure expected_remaining
    @ List.concat (List.init supplied (fun index -> [ Local_get (offset + index) ]))
    @ List.concat (List.init (max_arity - supplied) (fun _ -> unit))
    @ checked
    @ (checked
       @ [ Struct_get (context.closure_type, 0);
           (if tail then Return_call_ref context.call_type else Call_ref context.call_type) ])
    @ if tail then [ Unreachable ] else []

  and invoke_from_array context closure array consumed supplied expected_remaining =
    let checked = typed_closure context closure in
    let arguments =
      List.concat
        (List.init supplied
           (fun index ->
             [ Local_get array; Ref_as_non_null;
               Ref_cast { nullable = false; heap = Type context.argument_array_type };
               Local_get consumed; I32_const (Int32.of_int index); I32_binary I32_add;
               Array_get context.argument_array_type ]))
    in
    check_typed_closure context closure expected_remaining
    @ arguments
    @ List.concat (List.init (max_arity - supplied) (fun _ -> unit))
    @ checked @ (checked @ [ Struct_get (context.closure_type, 0); Call_ref context.call_type ])

  and make_typed_closure context outer code arity free =
    let captures = fresh_value outer in
    [ Ref_func code; I32_const (Int32.of_int arity); I32_const 0l;
      I32_const (Int32.of_int max_fields); Array_new_default context.argument_array_type;
      I32_const (Int32.of_int max_fields); Array_new_default context.capture_array_type; Local_set captures ]
    @ List.concat_map
        (fun (slot, captured) ->
          [ Local_get captures; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.capture_array_type }; I32_const (Int32.of_int slot) ]
          @ (match Ident.Map.find_opt captured outer.bindings with
            | Some (Cell _) -> fail ("closure capture of mutable local cell is unsupported: " ^ local_name captured)
            | Some bound -> binding context outer bound
            | None -> fail ("missing closure capture " ^ local_name captured))
          @ [ Array_set context.capture_array_type ])
        (List.mapi (fun index captured -> index, captured) free)
    @ [ Local_get captures; Ref_as_non_null;
        Ref_cast { nullable = false; heap = Type context.capture_array_type };
        Struct_new context.closure_type ]

  and typed_application ?(tail = false) context frame (apply : Lambda.lambda_apply) =
    let compile frame expression = compile context frame expression in
    let location = Debuginfo.Scoped_location.to_location apply.ap_loc in
    let argument_count = List.length apply.ap_args in
    (* Lambda may flatten a short call followed by another application into
       one apply node.  Enforce the bound at each actual callee, not against
       the total number of arguments across those distinct source stages. *)
    let target =
      try Language_type.application context.language_types apply
      with Language_type.Error message -> raise (Unsupported { location; message })
    in
    let direct_self_tail =
      tail
      &&
      match apply.ap_func, frame.recursive_self, target.stages with
      | (Lambda.Lvar id | Lambda.Lmutvar id), Some self, Some (arity :: _)
        when Ident.same id self && Int.equal arity argument_count -> true      | _ -> false
    in
    let closure = fresh_value frame in
    let arguments = List.map (fun _ -> fresh_value frame) apply.ap_args in
    let target_code = compile frame apply.ap_func @ [ Local_set closure ] in
    let argument_code =
      List.concat_map (fun (argument, local) -> compile frame argument @ [ Local_set local ])
        (List.combine apply.ap_args arguments)
    in
    let rec result_shape depth shape =
      if depth = 0 then shape
      else
        match shape with
        | Language_type.Arrow (_, result) -> result_shape (depth - 1) result
        | _ -> raise (Unsupported { location; message = "application exceeds its proven arrow" })
    in
    let partial count =
      let array = fresh_value frame in
      let copy =
        List.concat
          (List.init max_fields
             (fun index ->
               typed_closure context closure @ [ Struct_get (context.closure_type, 2); I32_const (Int32.of_int index); I32_binary I32_gt_s;
                 If (Block_empty,
                     [ Local_get array; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.argument_array_type };
                       I32_const (Int32.of_int index) ]
                     @ typed_closure context closure
                     @ [ Struct_get (context.closure_type, 3); Ref_as_non_null;
                         I32_const (Int32.of_int index); Array_get context.argument_array_type;
                         Array_set context.argument_array_type ], []) ]))
      in
      let append =
        List.concat
          (List.init count
             (fun index ->
               [ Local_get array; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.argument_array_type } ]
               @ typed_closure context closure
               @ [ Struct_get (context.closure_type, 2); I32_const (Int32.of_int index); I32_binary I32_add;
                   Local_get (List.nth arguments index); Array_set context.argument_array_type ]))
      in
      let create =
        typed_closure context closure @ [ Struct_get (context.closure_type, 0) ]
        @ typed_closure context closure @ [ Struct_get (context.closure_type, 1) ]
        @ typed_closure context closure
        @ [ Struct_get (context.closure_type, 2); I32_const (Int32.of_int count); I32_binary I32_add;
            Local_get array; Ref_as_non_null;
            Ref_cast { nullable = false; heap = Type context.argument_array_type } ]
        @ typed_closure context closure @ [ Struct_get (context.closure_type, 4); Struct_new context.closure_type ]
      in
      [ I32_const (Int32.of_int max_fields); Array_new_default context.argument_array_type; Local_set array ]
      @ copy @ append @ create
    in
    let rec dynamic residual argument_offset =
      let pending_arguments = fresh_value frame in
      let used = fresh_i32 frame () in
      let remaining = fresh_i32 frame () in
      let arguments_left = [ Local_get remaining; Local_get used; I32_binary I32_sub ] in
      let finish_partial =
        let array = fresh_value frame in
        let available = fresh_i32 frame () in
        let copy =
          List.concat
            (List.init max_fields
               (fun index ->
                 typed_closure context closure
                 @ [ Struct_get (context.closure_type, 2);
                     I32_const (Int32.of_int index); I32_binary I32_gt_s;
                     If (Block_empty,
                         [ Local_get array; Ref_as_non_null;
                           Ref_cast { nullable = false; heap = Type context.argument_array_type };
                           I32_const (Int32.of_int index) ]
                         @ typed_closure context closure
                         @ [ Struct_get (context.closure_type, 3); Ref_as_non_null;
                             I32_const (Int32.of_int index); Array_get context.argument_array_type;
                             Array_set context.argument_array_type ], []) ]))
        in
        let append =
          List.concat
            (List.init residual
               (fun index ->
                 [ I32_const (Int32.of_int index); Local_get available;
                   I32_binary I32_lt_s;
                   If (Block_empty,
                       [ Local_get array; Ref_as_non_null;
                         Ref_cast { nullable = false; heap = Type context.argument_array_type } ]
                       @ typed_closure context closure
                       @ [ Struct_get (context.closure_type, 2); I32_const (Int32.of_int index);
                           I32_binary I32_add;
                           Local_get pending_arguments; Ref_as_non_null;
                           Ref_cast { nullable = false; heap = Type context.argument_array_type };
                           I32_const (Int32.of_int index); Array_get context.argument_array_type;
                           Array_set context.argument_array_type ], []) ]))
        in
        [ Local_get remaining; Local_get used; I32_binary I32_sub; Local_set available ]
        @ [ I32_const (Int32.of_int max_fields);
            Array_new_default context.argument_array_type; Local_set array ]
        @ copy @ append
        @ typed_closure context closure @ [ Struct_get (context.closure_type, 0) ]
        @ typed_closure context closure @ [ Struct_get (context.closure_type, 1) ]
        @ typed_closure context closure
        @ [ Struct_get (context.closure_type, 2); Local_get available; I32_binary I32_add;
            Local_get array; Ref_as_non_null;
            Ref_cast { nullable = false; heap = Type context.argument_array_type } ]
        @ typed_closure context closure @ [ Struct_get (context.closure_type, 4);
            Struct_new context.closure_type; Br 2 ]
      in
      let rec choices arity =
        if arity > residual then [ Unreachable ]
        else
          let invocation = invoke_from_array context closure pending_arguments used arity None in
          let body =
            if arity = residual then invocation @ [ Br (arity + 1) ]
            else
              invocation @ [ Local_set closure;
                Local_get used; I32_const (Int32.of_int arity); I32_binary I32_add; Local_set used;
                Br arity ]
          in
          closure_remaining context closure
          @ [ I32_const (Int32.of_int arity); I32_binary I32_eq;
              If (Block_empty, body, choices (arity + 1)) ]
      in
      check_typed_closure context closure None
      @ [ I32_const (Int32.of_int max_fields);
          Array_new_default context.argument_array_type; Local_set pending_arguments ]
      @ List.concat
          (List.init residual
             (fun index ->
               [ Local_get pending_arguments; Ref_as_non_null;
                 Ref_cast { nullable = false; heap = Type context.argument_array_type };
                 I32_const (Int32.of_int index);
                 Local_get (List.nth arguments (argument_offset + index)); Array_set context.argument_array_type ]))
      @ [ I32_const 0l; Local_set used; I32_const (Int32.of_int residual); Local_set remaining;
          Block (Block_value eqref,
            [ Loop (Block_empty,
                [ Local_get used; Local_get remaining; I32_binary I32_eq;
                  If (Block_empty, [ Local_get closure; Br 2 ], []) ]
                @ check_typed_closure context closure None
                @ closure_remaining context closure
                @ [ I32_unary I32_eqz;
                    If (Block_empty,
                        (* A compiler-generated activation consumes no source
                           argument.  Return to the loop head without adding
                           an If around the positive-arity choice nest: its
                           existing branch depths depend on that nest. *)
                        invoke_from_array context closure pending_arguments used 0 (Some 0)
                        @ [ Local_set closure; Br 1 ], []) ]
                @ closure_remaining context closure
                @ [ I32_const 1l; I32_binary I32_lt_u; If (Block_empty, [ Unreachable ], []) ]
                @ closure_remaining context closure
                @ arguments_left @ [ I32_binary I32_gt_u;
                    If (Block_empty, finish_partial, []) ]
                @ choices 1);
              Unreachable ]) ]
    and continue shape remaining offset stages =
      match stages with
      | None | Some [] ->
          if remaining > max_arity then fail ~location "dynamic application arity exceeds 16";
          if remaining = 0 then [ Local_get closure ] else dynamic remaining (offset - closure - 1)
      | Some (arity :: rest) when remaining < arity ->
          check_typed_closure context closure (Some arity)
          @ if remaining = 0 then [ Local_get closure ] else partial remaining
      | Some (arity :: rest) ->
          let next_stages = match rest with [] -> None | _ -> Some rest in
          let invocation = invoke ~tail:direct_self_tail context closure offset arity (Some arity) in
          if remaining = arity then invocation
          else invocation @ [ Local_set closure ]
               @ continue (result_shape arity shape) (remaining - arity) (offset + arity) next_stages
    in
    (* Saved arguments immediately follow the target's local within this frame. *)
    argument_code @ target_code @ continue target.shape argument_count (closure + 1) target.stages

  and binding context frame = function
    | Local index -> [ Local_get index ]
    | Cell index ->
        [ Local_get index; Ref_as_non_null;
          Ref_cast { nullable = false; heap = Type context.block_type };
          Struct_get (context.block_type, 2) ]
    | Captured { slot; capture } ->
        typed_closure context capture @ [ Struct_get (context.closure_type, 4); Ref_as_non_null;
          I32_const (Int32.of_int slot); Array_get context.capture_array_type ]
    | Global index -> [ Global_get index ]
    | Exception { value; _ } -> [ Local_get value ]

  and make_block context frame tag tag_info args =
    let compile frame expression = compile context frame expression in
    let length = List.length args in
    if length > max_fields then fail "block exceeds the private 16-field limit";
    let semantic_tag =
      match tag_info with
      | Lambda.Blk_class | Lambda.Blk_poly_var _ -> fail "OO blocks and polymorphic variants are unsupported"
      | Lambda.Blk_extension_slot | Lambda.Blk_extension _ | Lambda.Blk_record_ext _ | Lambda.Blk_record_inlined _
      | Lambda.Blk_tuple | Lambda.Blk_array | Lambda.Blk_record _ | Lambda.Blk_module _ | Lambda.Blk_module_export _
      | Lambda.Blk_some | Lambda.Blk_some_not_nested | Lambda.Blk_constructor _ | Lambda.Blk_na _ -> tag
    in
    let values =
      match tag_info with
      | Lambda.Blk_extension_slot ->
          (match args with
          | [ Lambda.Lconst (Lambda.Const_immstring _) ] -> []
          | _ -> fail "a generative exception constructor must have only the frontend's immutable provenance name")
      | _ -> List.concat_map (compile frame) args
    in
    let is_module_export = match tag_info with Lambda.Blk_module_export _ -> true | _ -> false in
    if frame.module_root && is_module_export then (
      List.concat
        (List.mapi
           (fun index arg ->
             let temporary = fresh_value frame in
             compile frame arg @ [ Local_set temporary; Global_get context.root; Ref_as_non_null;
                                   Ref_cast { nullable = false; heap = Type context.block_type };
                                   Local_get temporary; Struct_set (context.block_type, index + 2) ])
           args)
      @ [ Global_get context.root ])
    else
      [ I32_const (Int32.of_int semantic_tag); I32_const (Int32.of_int length) ] @ values
      @ List.concat (List.init (max_fields - (match tag_info with Lambda.Blk_extension_slot -> 0 | _ -> length)) (fun _ -> unit))
      @ [ Struct_new context.block_type ]

  and primitive ?(tail = false) context frame location operation args =
    let compile ?(tail = false) frame expression = compile ~tail context frame expression in
    let branch_result instructions =
      if tail then
        (* Give the whole conditional a value on its non-recursive branch even
           when the recursive branch returns directly to the function caller. *)
        [ Block (Block_empty, instructions @ [ Return ]); Unreachable ]
      else instructions
    in
    match operation, args with
    | Lambda.Pgetglobal id, [] ->
        if Ident.same id context.module_ident then read context.root
        else (
          match Ident.Map.find_opt id context.globals with
          | Some global -> read global.global_index
          | None -> fail ~location ("required global has no explicitly imported module root: " ^ unit_name id))
    | Lambda.Psetglobal id, [ expression ] when Ident.same id context.module_ident ->
        let previous = frame.module_root in
        frame.module_root <- true;
        let lowered =
          match compile frame expression with
          | instructions -> frame.module_root <- previous; instructions
          | exception error -> frame.module_root <- previous; raise error
        in
        lowered @ [ Global_set context.root ] @ unit
    | Lambda.Psetglobal id, _ ->
        fail ~location ("mutation of foreign or malformed module global is unsupported: " ^ unit_name id)
    | Lambda.Pmakeblock (tag, info, _, _), args -> make_block context frame tag info args
    | Lambda.Pfield (index, _, _, _), [ receiver ] ->
        if index < 0 || index >= max_fields then fail ~location "field index exceeds 16-field blocks";
        compile frame receiver @ inspect_block context @ [ Struct_get (context.block_type, index + 2) ]
    | Lambda.Psetfield (index, _, _, _), [ receiver; value ] ->
        if index < 0 || index >= max_fields then fail ~location "field index exceeds 16-field blocks";
        let target = fresh_value frame and item = fresh_value frame in
        compile frame receiver @ [ Local_set target ] @ compile frame value @ [ Local_set item ]
        @ [ Local_get target ] @ inspect_block context @ [ Local_get item; Struct_set (context.block_type, index + 2) ] @ unit
    | Lambda.Pignore, [ expression ] -> compile frame expression @ [ Drop ] @ unit
    | Lambda.Pccall description, [ left; right ] when String.equal description.prim_name "#extension_slot_eq" ->
        compile frame left @ inspect_block context @ [ Struct_get (context.block_type, 2) ]
        @ compile frame right @ [ Ref_eq; Ref_i31 ]
    | Lambda.Pccall description, _ -> fail ~location ("external/FFI primitive is not in the portable core: " ^ description.prim_name)
    | Lambda.Praise Lambda.Raise_regular, [ expression ] ->
        compile frame expression @ [ Throw context.exception_tag; Unreachable ]
    | Lambda.Praise (Lambda.Raise_reraise | Lambda.Raise_notrace), [ Lambda.Lvar id ] -> (
        match Ident.Map.find_opt id frame.bindings with
        | Some (Exception { exnref; _ }) -> [ Local_get exnref; Throw_ref; Unreachable ]
        | _ -> fail ~location "reraise must name the exnref-bound current handler value")
    | Lambda.Praise _, _ -> fail ~location "malformed raise/reraise in the bounded EH slice"
    | Lambda.Paddint, _ -> integer_binary context frame location args I32_add
    | Lambda.Psubint, _ -> integer_binary context frame location args I32_sub
    | Lambda.Pmulint, _ -> integer_binary context frame location args I32_mul
    | Lambda.Pdivint _, _ -> integer_binary context frame location args I32_div_s
    | Lambda.Pmodint _, _ -> integer_binary context frame location args I32_rem_s
    | Lambda.Pandint, _ -> integer_binary context frame location args I32_and
    | Lambda.Porint, _ -> integer_binary context frame location args I32_or
    | Lambda.Pxorint, _ -> integer_binary context frame location args I32_xor
    | Lambda.Plslint, _ -> integer_binary context frame location args I32_shl
    | Lambda.Plsrint, [ left; right ] ->
        (* [unbox] sign-extends an i31. OCaml logical right shift instead
           treats its bounded integer as an unsigned 31-bit value. *)
        unbox (compile frame left) @ [ I32_const 0x7fffffff_l; I32_binary I32_and ]
        @ unbox (compile frame right) @ [ I32_binary I32_shr_u; Ref_i31 ]
    | Lambda.Pasrint, _ -> integer_binary context frame location args I32_shr_s
    | Lambda.Pnegint, [ arg ] -> [ I32_const 0l ] @ unbox (compile frame arg) @ [ I32_binary I32_sub; Ref_i31 ]
    | Lambda.Pintcomp comparison, _ -> comparison_op context frame location args comparison
    | Lambda.Pphyscomp comparison, [ left; right ] ->
        compile frame left @ compile frame right
        @ [ Ref_eq; (match comparison with Lambda.CPeq -> Nop | Lambda.CPneq -> I32_unary I32_eqz); Ref_i31 ]
    | Lambda.Pphyscomp _, _ -> fail ~location "physical comparison expects two arguments"
    | Lambda.Pnot, [ arg ] -> unbox (compile frame arg) @ [ I32_unary I32_eqz; Ref_i31 ]
    | Lambda.Psequand, [ left; right ] ->
        condition compile frame left @ [ If (Block_value eqref, branch_result (compile ~tail frame right), unit) ]
    | Lambda.Psequor, [ left; right ] ->
        condition compile frame left @ [ If (Block_value eqref, [ I32_const 1l; Ref_i31 ], branch_result (compile ~tail frame right)) ]
    | Lambda.Poffsetint offset, [ arg ] ->
        (match const_int_value ~location offset with Ok _ -> () | Error error -> raise (Unsupported error));
        unbox (compile frame arg) @ [ I32_const (Int32.of_int offset); I32_binary I32_add; Ref_i31 ]
    | Lambda.Poffsetref _, _ ->
        fail ~location "Poffsetref is outside the accepted bounded slice; use explicit source ref-field assignment"
    | Lambda.Pisint _, [ arg ] -> compile frame arg @ [ Ref_test { nullable = false; heap = I31 }; Ref_i31 ]
    | Lambda.Pmakearray (kind, _), args -> (
        match kind with
        | Lambda.Pgenarray | Lambda.Paddrarray | Lambda.Pintarray -> make_block context frame 0 Lambda.Blk_array args
        | Lambda.Pfloatarray -> fail ~location "float arrays are outside the bounded value representation")
    | Lambda.Parraylength _, [ arg ] -> compile frame arg @ inspect_block context @ [ Struct_get (context.block_type, 1); Ref_i31 ]
    | (Lambda.Parrayrefu _ | Lambda.Parrayrefs _), [ target; index ] -> array_access context frame location target index
    | (Lambda.Parraysetu _ | Lambda.Parraysets _), [ target; index; value ] ->
        let array = fresh_value frame and slot = fresh_value frame and item = fresh_value frame in
        compile frame target @ [ Local_set array ] @ compile frame index @ [ Local_set slot ]
        @ compile frame value @ [ Local_set item ]
        @ check_bounds context array slot @ computed_set context array slot item
    | operation, args ->
        ignore args;
        fail ~location
          (Format.asprintf "unsupported Lambda primitive for private Wasm lowering: %a" Printlambda.primitive operation)

  and check_bounds context array index =
    [ Local_get index; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; I32_const 0l; I32_binary I32_lt_s;
      If (Block_empty, [ Unreachable ], []);
      Local_get index; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; Local_get array ] @ inspect_block context
    @ [ Struct_get (context.block_type, 1); I32_binary I32_ge_u; If (Block_empty, [ Unreachable ], []) ]

  and computed_set context array slot item =
    let rec choose index =
      if index = max_fields then [ Unreachable ]
      else
        [ Local_get slot; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; I32_const (Int32.of_int index); I32_binary I32_eq;
          If (Block_empty,
            [ Local_get array; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type }; Local_get item; Struct_set (context.block_type, index + 2) ],
            choose (index + 1)) ]
    in
    choose 0 @ unit

  and array_access context frame _location target index =
    let compile frame expression = compile context frame expression in
    let array = fresh_value frame and slot = fresh_value frame in
    let rec choose field_index =
      if field_index = max_fields then [ Unreachable ]
      else
        [ Local_get slot; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; I32_const (Int32.of_int field_index); I32_binary I32_eq;
          If (Block_value eqref,
            [ Local_get array; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type }; Struct_get (context.block_type, field_index + 2) ],
            choose (field_index + 1)) ]
    in
    compile frame target @ [ Local_set array ] @ compile frame index @ [ Local_set slot ]
    @ check_bounds context array slot @ choose 0

  and integer_binary context frame location args operation =
    let compile frame expression = compile context frame expression in
    expect_arity location 2 args;
    match args with
    | [ left; right ] -> unbox (compile frame left) @ unbox (compile frame right) @ [ I32_binary operation; Ref_i31 ]
    | _ -> assert false

  and comparison_op context frame location args comparison =
    let compile frame expression = compile context frame expression in
    expect_arity location 2 args;
    let operation : i32_binary =
      match comparison with
      | Lambda.Ceq -> I32_eq | Lambda.Cne -> I32_ne | Lambda.Clt -> I32_lt_s
      | Lambda.Cgt -> I32_gt_s | Lambda.Cle -> I32_le_s | Lambda.Cge -> I32_ge_s
    in
    match args with
    | [ left; right ] -> unbox (compile frame left) @ unbox (compile frame right) @ [ I32_binary operation; Ref_i31 ]
    | _ -> assert false

  and switch ?(tail = false) context frame expression (cases : Lambda.lambda_switch) =
    let compile ?(tail = false) frame expression = compile ~tail context frame expression in
    if cases.sw_numblocks <> 0 || Option.is_some cases.sw_names then
      fail "only constant-integer Lambda switches are supported";
    let value = fresh_value frame in
    let rec branches = function
      | [] -> (match cases.sw_failaction with None -> [ Unreachable ] | Some fallback -> compile ~tail frame fallback)
      | (constant_value, body) :: rest ->
          (match const_int_value constant_value with
           | Ok _ -> ()
           | Error error -> raise (Unsupported error));
          [ Local_get value; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; I32_const (Int32.of_int constant_value); I32_binary I32_eq;
            If (Block_value eqref, compile ~tail frame body, branches rest) ]
    in
    compile frame expression @ [ Local_set value ] @ branches cases.sw_consts

  and compile ?(tail = false) context frame expression =
    let compile ?(tail = false) frame expression = compile ~tail context frame expression in
    match expression with
    | Lambda.Lvar id | Lambda.Lmutvar id -> (
        match Ident.Map.find_opt id frame.bindings with
        | Some value -> binding context frame value
        | None -> fail ("unbound Alpha/Lambda identifier: " ^ local_name id))
    | Lambda.Lconst value -> constant Location.none value
    | Lambda.Lapply application -> typed_application ~tail context frame application
    | Lambda.Lfunction definition ->
        let code, free = emit_function context frame None definition in
        make_typed_closure context frame code (List.length definition.params) free
    | Lambda.Llet (_, value_kind, id, value, body) ->
        let local = fresh_value frame in
        (match value with
        | Lambda.Lfunction definition ->
            context.metadata.functions <-
              Ident.Map.add id (List.length definition.params, max_arity) context.metadata.functions
        | _ -> ());
        context.metadata.kinds <-
          Ident.Map.add id
            (match value_kind with Lambda.Pintval -> `Integer | _ -> (match value with Lambda.Lfunction _ -> `Closure | _ -> `Block))
            context.metadata.kinds;
        compile frame value @ [ Local_set local ]
        @ compile ~tail { frame with bindings = Ident.Map.add id (Local local) frame.bindings } body
    | Lambda.Lmutlet (_, id, value, body) ->
        let cell = fresh_value frame in
        [ I32_const 0l; I32_const 1l ] @ compile frame value
        @ List.concat (List.init (max_fields - 1) (fun _ -> unit))
        @ [ Struct_new context.block_type; Local_set cell ]
        @ compile ~tail { frame with bindings = Ident.Map.add id (Cell cell) frame.bindings } body
    | Lambda.Lletrec (bindings, body) -> recursive_bindings ~tail context frame bindings body
    | Lambda.Lprim (operation, args, location) ->
        primitive ~tail context frame (Debuginfo.Scoped_location.to_location location) operation args
    | Lambda.Lswitch (value, cases, location) ->
        (try switch ~tail context frame value cases with Unsupported error -> raise (Unsupported { error with location = Debuginfo.Scoped_location.to_location location }))
    | Lambda.Lsequence (left, right) -> compile frame left @ [ Drop ] @ compile ~tail frame right
    | Lambda.Lifthenelse (test, ifso, ifnot) ->
        condition compile frame test @ [ If (Block_value eqref, compile ~tail frame ifso, compile ~tail frame ifnot) ]
    | Lambda.Lwhile (test, body) ->
        [ Block (Block_empty,
            [ Loop (Block_empty,
                condition compile frame test @ [ I32_unary I32_eqz; Br_if 1 ]
                @ compile frame body @ [ Drop; Br 0 ]) ]) ] @ unit
    | Lambda.Lfor (id, start, finish, direction, body) ->
        let index = fresh_value frame and limit = fresh_value frame in
        let step, comparison = match direction with Asttypes.Upto -> 1l, I32_gt_s | Asttypes.Downto -> -1l, I32_lt_s in
        let inner = { frame with bindings = Ident.Map.add id (Local index) frame.bindings } in
        compile frame start @ [ Local_set index ] @ compile frame finish @ [ Local_set limit ]
        @ [ Block (Block_empty,
              [ Loop (Block_empty,
                  [ Local_get index; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; Local_get limit; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true; I32_binary comparison; Br_if 1 ]
                  @ compile inner body
                  @ [ Drop;
                      (* An inclusive loop at an i31 endpoint must leave before
                         incrementing/decrementing outside the value domain. *)
                      Local_get index; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 };
                      Local_get limit; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 };
                      Ref_eq; Br_if 1;
                      Local_get index; Ref_as_non_null; Ref_cast { nullable = false; heap = I31 }; I31_get true;
                      I32_const step; I32_binary I32_add; Ref_i31; Local_set index; Br 0 ]) ]) ]
        @ unit
    | Lambda.Lassign (id, value) ->
        (match Ident.Map.find_opt id frame.bindings with
        | Some (Local local) -> compile frame value @ [ Local_set local ]
        | Some (Cell local) ->
            let item = fresh_value frame in
            compile frame value
            @ [ Local_set item; Local_get local; Ref_as_non_null;
                Ref_cast { nullable = false; heap = Type context.block_type };
                Local_get item; Struct_set (context.block_type, 2) ]
        | Some (Captured _) ->
            (* Captured mutable Lambda variables must use source ref cells; direct captured Lassign is not silently miscompiled. *)
            fail "direct assignment to captured mutable locals is unsupported; use an explicit GC ref cell"
        | Some (Global global) -> compile frame value @ [ Global_set global ]
        | Some (Exception _) -> fail "assignment to exception-handler values is invalid"
        | None -> fail ("assignment to unbound local: " ^ local_name id)) @ unit
    | Lambda.Ltrywith (body, id, handler) ->
        let exnref = fresh_exn frame and exception_value = fresh_value frame in
        let handled_frame = { frame with bindings = Ident.Map.add id (Exception { value = exception_value; exnref }) frame.bindings } in
        [ Block (Block_value eqref,
            [ Block (Block_type context.exn_result_type,
                [ Try_table (Block_empty,
                    [ { catch_tag = context.exception_tag; catch_label = 0; catch_ref = true } ],
                    compile frame body @ [ Br 2 ]);
                  Unreachable ]);
              Local_set exnref; Local_set exception_value ]
            @ compile ~tail handled_frame handler) ]
    | Lambda.Lstaticcatch (body, (jump, parameters), handler) ->
        if List.length parameters > max_fields then fail "static exit exceeds 16 values";
        let slots = List.init max_fields (fun _ -> fresh_value frame) in
        let tag = Builder.add_tag context.builder ~label:(Printf.sprintf "static-exit-%d" jump) context.control_tag_type in
        let handler_frame =
          List.fold_left
            (fun state (index, (id, _)) ->
              { state with bindings = Ident.Map.add id (Local (List.nth slots index)) state.bindings })
            frame (List.mapi (fun index parameter -> index, parameter) parameters)
        in
        let body_frame = { frame with jumps = (jump, tag) :: frame.jumps } in
        [ Block (Block_value eqref,
            [ Block (Block_type context.control_result_type,
                [ Try_table (Block_empty,
                    [ { catch_tag = tag; catch_label = 0; catch_ref = false } ],
                    (* A normal body result leaves both the catch and this
                       expression. Static exits still target the live tag. *)
                    compile ~tail body_frame body @ [ Br 2 ]);
                  Unreachable ]) ]
            @ List.concat_map (fun slot -> [ Local_set slot ]) (List.rev slots)
            @ compile ~tail handler_frame handler) ]
    | Lambda.Lstaticraise (jump, args) ->
        if List.length args > max_fields then fail "static raise exceeds 16 values";
        (match List.assoc_opt jump frame.jumps with
        | None -> fail (Printf.sprintf "static exit %d escapes its handled scope" jump)
        | Some tag ->
            List.concat_map (compile frame) args
            @ List.concat (List.init (max_fields - List.length args) (fun _ -> unit))
            @ [ Throw tag; Unreachable ])
    | Lambda.Lsend (_, _, _, _, location) ->
        fail ~location:(Debuginfo.Scoped_location.to_location location) "OO method dispatch is unsupported"
    | Lambda.Levent (body, _) -> compile ~tail frame body
    | Lambda.Lifused (_, body) -> compile ~tail frame body
    | Lambda.Lstringswitch (_, _, _, location) ->
        fail ~location:(Debuginfo.Scoped_location.to_location location) "string switches are unsupported"

  and recursive_bindings ?(tail = false) context frame bindings body =
    let compile ?(tail = false) frame expression = compile ~tail context frame expression in
    let activation_result (binding : Lambda.rec_binding) =
      match Language_type.value context.language_types binding.id with
      | Some { shape = Language_type.Arrow _; stages = Some (0 :: _) } -> true
      | Some _ | None -> false
    in
    let locals =
      List.map
        (fun ({ id; _ } : Lambda.rec_binding) -> id, fresh_value frame)
        bindings
    in
    let rec_frame =
      { frame with bindings = List.fold_left (fun map (id, local) -> Ident.Map.add id (Local local) map) frame.bindings locals }
    in
    let allocations =
      List.concat_map
        (fun (({ id; def } : Lambda.rec_binding) as binding) ->
          let local = List.assoc id locals in
          match def.body with
          | Lambda.Lprim (Lambda.Pmakeblock (tag, info, _, _), args, _) when def.attr.smuggled_lambda ->
              ignore (tag, info, args);
              [ Struct_new_default context.block_type; Local_set local ]
          | _ when not def.attr.smuggled_lambda || activation_result binding -> [ Struct_new_default context.closure_type; Local_set local ]
          | _ -> fail "generic recursive definition is not a known preallocated block or function")
        bindings
    in
    let initializers =
      List.concat_map
        (fun (({ id; def } : Lambda.rec_binding) as binding) ->
          let local = List.assoc id locals in
          match def.body with
          | Lambda.Lprim (Lambda.Pmakeblock (tag, info, _, _), args, _) when def.attr.smuggled_lambda ->
              let values = make_block context rec_frame tag info args in
              (* Decode the freshly created aggregate into the preallocated target slot-by-slot. *)
              let temporary = fresh_value rec_frame in
              values @ [ Local_set temporary; Local_get local; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type }; Local_get temporary; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type }; Struct_get (context.block_type, 0); Struct_set (context.block_type, 0) ]
              @ List.concat_map
                  (fun index ->
                    [ Local_get local; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type }; Local_get temporary; Ref_as_non_null; Ref_cast { nullable = false; heap = Type context.block_type }; Struct_get (context.block_type, index); Struct_set (context.block_type, index) ])
                  (List.init (max_fields + 1) (fun n -> n + 1))
            | _ when not def.attr.smuggled_lambda || activation_result binding ->
                let code, free = emit_function context rec_frame (Some id) def in
                let temporary = fresh_value rec_frame in
                make_typed_closure context rec_frame code (List.length def.params) free
                @ [ Local_set temporary ]
                @ List.concat_map
                    (fun field ->
                      typed_closure context local @ typed_closure context temporary
                      @ [ Struct_get (context.closure_type, field); Struct_set (context.closure_type, field) ])
                    [ 0; 1; 2; 3; 4 ]
            | _ -> assert false)
        bindings
    in
    allocations @ initializers @ compile ~tail rec_frame body
end

let validate_capture capture =
  let ( let* ) = Result.bind in
  let* module_name =
    match capture.module_name with Known value -> Ok value | Unknown { reason } -> unsupported reason | Error { message } -> unsupported message
  in
  if String.equal module_name "" || String.contains module_name '/' || String.contains module_name '\\' then
    unsupported ("invalid compilation-unit identity for Wasm output: " ^ module_name)
  else if capture.program.main_module_block_size < 0 || capture.program.main_module_block_size > max_fields then
    unsupported ("module root size exceeds the private 16-field representation: " ^ module_name)
  else if List.length capture.export_identifiers <> capture.program.main_module_block_size then
    unsupported "export identifiers and main_module_block_size disagree; refusing to fabricate exports"
  else Ok module_name

let cmi_id capture : I.evidence * I.evidence * I.evidence * I.cmi_crc list =
  match capture.output_prefix with
  | Known prefix ->
      let raw_path = prefix ^ ".cmi" in
      let path = if Filename.is_relative raw_path then Filename.concat (Sys.getcwd ()) raw_path else raw_path in
      if not (Sys.file_exists path) then
        ( Unknown "CMI is absent at the capture boundary", Unknown path, Unknown "CMI signature unavailable", [] )
      else (
        try
          let info = Cmi_format.read_cmi path in
          let crcs = List.map (fun (name, digest) -> { I.unit_name = name; digest = Option.map Digest.to_hex digest }) info.cmi_crcs in
          let own = match crcs with { digest = Some digest; _ } :: _ -> I.Known digest | _ -> I.Unknown "own CMI BLAKE128 digest is absent" in
          let rendered = Format.asprintf "%a" Printtyp.signature info.cmi_sign in
          (own, Known path, Known rendered, crcs)
        with _ ->
          ( Unknown "trusted CMI read failed at capture boundary", Unknown path,
            Unknown "CMI signature could not be decoded", [] ))
  | Unknown { reason } -> (Unknown reason, Unknown reason, Unknown reason, [])
  | Error { message } -> (Unknown message, Unknown message, Unknown message, [])

let lower ?artifact_directory ~cmjs capture () =
  match validate_capture capture with
  | Error _ as error -> error
  | Ok module_name ->
      (try
         let cmi_types = Language_type.analyze_program ?artifact_directory ~cmjs capture () in
         let builder = Builder.create () in
         let call_type, closure_type, block_type, argument_array_type, capture_array_type,
             exn_result_type, control_result_type = add_core_types builder in
         let metadata = { functions = Ident.Map.empty; kinds = Ident.Map.empty; imported_exceptions = Ident.Map.empty } in
         let temporary_context =
           { builder; module_ident = capture.program.module_ident; block_type; closure_type; call_type;
             argument_array_type; capture_array_type;
             exn_result_type; control_result_type; control_tag_type = Type_index (-1); exception_tag = Tag_index (-1);
             root = Global_index (-1); registration_flag = Global_index (-1); initialization_flag = Global_index (-1);
             globals = Ident.Map.empty; metadata; language_types = cmi_types }
         in
         let registration_type, initialize_type, main_type, exception_type, control_type = add_types temporary_context in
         let dependencies_in_order = Ident.Set.elements capture.program.required_globals in
         let exception_tag, exception_owner =
           match dependencies_in_order with
           | [] -> Builder.add_tag builder ~label:"canonical OCaml exception" exception_type, import_namespace capture.program.module_ident
           | owner :: _ ->
               Builder.import_tag builder ~module_name:(import_namespace owner) ~name:"ocaml_exception" exception_type,
               import_namespace owner
         in
         let globals =
           Ident.Set.elements capture.program.required_globals
           |> List.map (fun id ->
                  let global_index =
                    Builder.import_global builder ~module_name:(import_namespace id) ~name:"unit_root"
                      { global_value = eqref; global_mutable = true }
                  in
                  let register =
                    Builder.import_function builder ~module_name:(import_namespace id) ~name:(register_name id) registration_type
                  in
                  let initialize =
                    Builder.import_function builder ~module_name:(import_namespace id) ~name:"initialize" initialize_type
                  in
                  id, { global_index; register; initialize })
         in
         let registration_flag = Builder.add_global builder ~mutable_:true I32 (Const_i32 0l) ~label:"registration once" in
         let initialization_flag = Builder.add_global builder ~mutable_:true I32 (Const_i32 0l) ~label:"initialization once" in
         let root = Builder.add_global builder ~mutable_:true eqref (Const_ref_null Eq) ~label:"registered module root" in
         let context =
           { temporary_context with control_tag_type = control_type; exception_tag; root; registration_flag; initialization_flag;
             globals = List.fold_left (fun map (id, value) -> Ident.Map.add id value map) Ident.Map.empty globals }
         in
         let register = Builder.reserve_function builder ~label:("register_" ^ module_name) registration_type in
         let initialize = Builder.reserve_function builder ~label:"initialize" ~locals:(function_locals ()) initialize_type in
         let main = Builder.reserve_function builder ~label:"main" ~locals:[ Some "root", eqref ] main_type in
         let frame = new_frame Ident.Map.empty in
         let code = Compile.compile context frame capture.program.code in
         Builder.define_function builder register
           [ Global_get registration_flag;
             If (Block_empty,
               [ Global_get root; Local_get 0; Ref_eq; I32_unary I32_eqz; If (Block_empty, [ Unreachable ], []) ],
               [ Local_get 0; Global_set root; I32_const 1l; Global_set registration_flag ]) ];
         let dependencies =
           List.concat_map
             (fun { global_index; register; initialize } ->
               [ Global_get global_index; Ref_as_non_null; Ref_cast { nullable = false; heap = Type block_type }; Call register; Call initialize ])
             (List.map snd globals)
         in
         let initialization_code =
           [ Block (Block_empty,
               [ Global_get initialization_flag; I32_unary I32_eqz;
                 If (Block_empty,
                   [ Global_get root; Ref_as_non_null; Drop; I32_const 1l; Global_set initialization_flag ]
                   @ dependencies @ code @ [ Drop; I32_const 2l; Global_set initialization_flag ],
                   [ Global_get initialization_flag; I32_const 2l; I32_binary I32_eq; I32_unary I32_eqz;
                     If (Block_empty, [ Unreachable ], []) ]);
                 Return ]) ]
         in
         Builder.define_function builder initialize
           [ Block (Block_type exn_result_type,
               [ Try_table (Block_empty,
                   [ { catch_tag = exception_tag; catch_label = 0; catch_ref = true } ],
                   initialization_code);
                 Unreachable ]);
             Local_set value_locals; Local_get 0; Ref_cast { nullable = false; heap = Type block_type }; Local_set 0; I32_const 3l; Global_set initialization_flag;
             Local_get value_locals; Throw_ref ];
         Builder.define_function builder main
           [ Global_get root; Ref_is_null;
             If (Block_value eqref,
               ([ I32_const 0l; I32_const (Int32.of_int capture.program.main_module_block_size) ]
                @ List.concat (List.init max_fields (fun _ -> unit))
                @ [ Struct_new block_type; Local_set 0; Local_get 0; Ref_as_non_null;
                    Ref_cast { nullable = false; heap = Type block_type }; Call register; Call initialize; Global_get root ]),
               [ Call initialize; Global_get root ]) ];
         let export_query_type =
           Builder.add_type builder
             (subtype ~label:"private-export-observer" (Composite_func (func_type [ I32 ] [ eqref ])))
         in
         let rec export_at index =
            if index >= max_fields then [ Unreachable ]
           else
             [ Local_get 0; I32_const (Int32.of_int index); I32_binary I32_eq;
               If (Block_value eqref,
                 [ Global_get root; Ref_as_non_null; Ref_cast { nullable = false; heap = Type block_type };
                   Struct_get (block_type, index + 2) ],
                 export_at (index + 1)) ]
         in
         let get_export = Builder.add_function builder ~label:"private get_export" export_query_type (export_at 0) in
         Builder.export_function builder "get_export" get_export;
         Builder.export_function builder ("register_" ^ module_name) register;
         Builder.export_function builder "initialize" initialize;
         Builder.export_function builder "main" main;
         Builder.export_global builder "unit_root" root;
         Builder.export_global builder "Main" root;
         Builder.export_tag builder "ocaml_exception" exception_tag;
         (match Builder.serialize builder with
         | Error message -> unsupported ("typed Wasm writer rejected generated module " ^ module_name ^ ": " ^ message)
         | Ok wasm ->
             let own_digest, cmi_path, cmi_sign, crcs = cmi_id capture in
             let required_globals =
               Ident.Set.elements capture.program.required_globals
               |> List.map (fun id -> { I.module_name = unit_name id; export_name = "unit_root"; kind = I.Module_root })
             in
             let exports =
               List.mapi
                 (fun ordinal id ->
                   let source_name = Ident.name id in
                   let value_kind =
                    match Language_type.language cmi_types source_name with Some _ -> `Closure | None -> `Eqref
                  in
                  { I.source_name; ordinal; value_kind })
                 capture.export_identifiers
             in
             let export_shapes =
               List.map
                 (fun ({ I.source_name; _ } : I.export) ->
                   let exported = Language_type.export_shape cmi_types source_name in
                   { I.source_name; shape = exported.shape; stages = exported.stages;
                    nested = exported.nested })
                 exports
             in
             let type_identities =
               List.map
                 (fun ({ I.source_name; ordinal; _ } : I.export) ->
                   ignore ordinal;
                   ignore (Language_type.representation cmi_types source_name);
                     (* The source lambda evidence retains structured recursive shapes for type
     validation; unresolved list/object constructors never become call proofs. *)
                   let scope = module_name in
                  { I.scope; identity = Printf.sprintf "%s/%d" source_name ordinal;
                    representation = Language_type.representation cmi_types source_name })
                 exports
             in
             let signatures =
               List.filter_map
                 (fun ({ I.source_name; ordinal; _ } : I.export) ->
                   ignore ordinal;
                   match Language_type.language cmi_types source_name with
                   | None -> None
                   | Some { Language_type.parameters; language_parameters; result } ->
                      if parameters = [] || language_parameters = [] || String.equal result "" then
                        invalid_arg "empty CMW closure language signature";
                       Some { I.owner = module_name; export_name = source_name;
                              parameters = List.map (fun _ -> "eqref") parameters; results = [ "eqref" ];
                              convention = call_convention; language_parameters; language_result = result })
                 exports
             in
             let info : I.t =
               { format = I.current_format; version = I.current_version; report_abi = "CMW.report-abi.v1";
                 compiler_syntax = Config.version; compiler_revision = Unknown "entry must supply the compiled source revision";
                 module_name; cmi_digest = own_digest; cmi_path; cmi_sign; cmi_all_cmi_crcs = crcs;
                 source_filename = (match capture.source_filename with Known value -> Known value | Unknown { reason } -> Unknown reason | Error { message } -> Unknown message);
                 output_prefix = (match capture.output_prefix with Known value -> Known value | Unknown { reason } -> Unknown reason | Error { message } -> Unknown message);
                 main_module_block_size = capture.program.main_module_block_size;
                 required_globals; exports; export_shapes; type_identities; signatures;
                 tags = [ { I.owner = exception_owner; export_name = "ocaml_exception"; payload = [ "eqref(original OCaml exception aggregate)" ] } ];
                 canonical_root = canonical_global_name capture.program.module_ident;
                 root_layout = canonical_layout;
                 registration_table =
                   { I.import_module = module_name; import_name = module_name; export_name = "unit_root";
                     function_name = "register_" ^ module_name; arity = 1 }
                   :: (dependencies_in_order
                       |> List.map (fun id ->
                         { I.import_module = unit_name id; import_name = unit_name id; export_name = "unit_root";
                           function_name = register_name id; arity = 1 }));
                 initialization_export = "initialize"; main_export = "main"; root_global_export = "unit_root";
                 integer_representation;
                 unknowns = [] (* Limitations are documented, not unresolved CMI diagnostics. *) }
             in
             Ok (wasm, info))
       with
       | Language_type.Error message -> unsupported message
       | Cmi_type.Error message -> unsupported message
       | Compile.Unsupported error -> Error error
       | Invalid_argument message -> unsupported message
       | Validate.Invalid message -> unsupported ("writer validation: " ^ message))

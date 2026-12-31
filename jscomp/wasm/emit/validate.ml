open Ast

exception Invalid of string

type limits = {
  max_entities : int;
  max_vector_length : int;
  max_name_bytes : int;
  max_body_bytes : int;
  max_module_bytes : int;
  max_control_depth : int;
}

let default_limits =
  {
    max_entities = 100_000;
    max_vector_length = 1_000_000;
    max_name_bytes = 1_048_576;
    max_body_bytes = 16_777_216;
    max_module_bytes = 67_108_864;
    max_control_depth = 1024;
  }

let invalidf fmt = Printf.ksprintf (fun message -> raise (Invalid message)) fmt
let index_of_type (Type_index index) = index
let index_of_func (Func_index index) = index
let index_of_global (Global_index index) = index
let index_of_table (Table_index index) = index
let index_of_tag (Tag_index index) = index

let utf8_valid text =
  let length = String.length text in
  let byte offset = Char.code text.[offset] in
  let continuation offset = offset < length && byte offset land 0xc0 = 0x80 in
  let rec scan offset =
    if offset = length then true
    else
      let first = byte offset in
      if first <= 0x7f then scan (offset + 1)
      else if first >= 0xc2 && first <= 0xdf then
        continuation (offset + 1) && scan (offset + 2)
      else if first = 0xe0 then
        offset + 2 < length
        && byte (offset + 1) >= 0xa0 && byte (offset + 1) <= 0xbf
        && continuation (offset + 2) && scan (offset + 3)
      else if (first >= 0xe1 && first <= 0xec) || first = 0xee || first = 0xef then
        continuation (offset + 1) && continuation (offset + 2)
        && scan (offset + 3)
      else if first = 0xed then
        offset + 2 < length
        && byte (offset + 1) >= 0x80 && byte (offset + 1) <= 0x9f
        && continuation (offset + 2) && scan (offset + 3)
      else if first = 0xf0 then
        offset + 3 < length
        && byte (offset + 1) >= 0x90 && byte (offset + 1) <= 0xbf
        && continuation (offset + 2) && continuation (offset + 3)
        && scan (offset + 4)
      else if first >= 0xf1 && first <= 0xf3 then
        continuation (offset + 1) && continuation (offset + 2)
        && continuation (offset + 3) && scan (offset + 4)
      else if first = 0xf4 then
        offset + 3 < length
        && byte (offset + 1) >= 0x80 && byte (offset + 1) <= 0x8f
        && continuation (offset + 2) && continuation (offset + 3)
        && scan (offset + 4)
      else false
  in
  scan 0

let check_label limits context = function
  | None -> ()
  | Some text ->
      if String.length text > limits.max_name_bytes then
        invalidf "%s exceeds the configured name bound" context;
      if not (utf8_valid text) then invalidf "%s is not valid UTF-8" context

let check_required_name limits context text = check_label limits context (Some text)

let check_vector limits context items =
  let length = List.length items in
  if length > limits.max_vector_length then
    invalidf "%s has %d entries, above the configured bound" context length;
  if Int64.of_int length > 0xffff_ffffL then invalidf "%s exceeds the u32 vector bound" context

let check_index entity_count kind index =
  if index < 0 || index >= entity_count then
    invalidf "%s index %d is outside 0..%d" kind index (entity_count - 1)

let check_u32 context value =
  if value < 0L || value > 0xffff_ffffL then invalidf "%s is outside the u32 range" context

type env = {
  limits : limits;
  module_ : module_;
  types_flat : subtype array;
  func_types : type_index array;
  globals_flat : global_type array;
  tables_flat : table_type array;
  tags_flat : type_index array;
  imported_global_count : int;
}

let filter_desc imports choose = List.filter_map choose imports
let func_import = function Import_func type_index -> Some type_index | _ -> None
let table_import = function Import_table table_type -> Some table_type | _ -> None
let global_import = function Import_global global_type -> Some global_type | _ -> None
let tag_import = function Import_tag type_index -> Some type_index | _ -> None

let type_index env (Type_index raw as index) =
  check_index (Array.length env.types_flat) "type" raw;
  index

let func_index env (Func_index raw as index) =
  check_index (Array.length env.func_types) "function" raw;
  index

let global_index env (Global_index raw as index) =
  check_index (Array.length env.globals_flat) "global" raw;
  index

let table_index env (Table_index raw as index) =
  check_index (Array.length env.tables_flat) "table" raw;
  index

let tag_index env (Tag_index raw as index) =
  check_index (Array.length env.tags_flat) "tag" raw;
  index

let definition env requested =
  let (Type_index index) = type_index env requested in
  env.types_flat.(index)

let function_signature env index =
  let (Func_index raw) = func_index env index in
  match (definition env env.func_types.(raw)).composite with
  | Composite_func signature -> signature
  | _ -> invalidf "function index %d does not name a function type" raw

let tag_signature env index =
  let (Tag_index raw) = tag_index env index in
  match (definition env env.tags_flat.(raw)).composite with
  | Composite_func signature ->
      if signature.results <> [] then invalidf "tag %d has nonempty results" raw;
      signature
  | _ -> invalidf "tag %d does not name a function type" raw

let value_equal left right =
  match (left, right) with
  | I32, I32 | I64, I64 | F64, F64 -> true
  | Ref left, Ref right -> left = right
  | _ -> false

let storage_equal left right =
  match (left, right) with
  | Value left, Value right -> value_equal left right
  | Packed left, Packed right -> left = right
  | _ -> false

let composite_kind = function
  | Composite_func _ -> Func
  | Composite_struct _ -> Struct
  | Composite_array _ -> Array

let heap_subtype env left right =
  if left = right then true
  else
    match (left, right) with
    | None_heap, (Any | Eq | I31 | Struct | Array) -> true
    | None_heap, Type index ->
        (match (definition env index).composite with
        | Composite_func _ -> false
        | Composite_struct _ | Composite_array _ -> true)
    | No_func, (Func | Type _) ->
        right = Func
        ||
        (match right with
        | Type index -> (match (definition env index).composite with Composite_func _ -> true | _ -> false)
        | _ -> false)
    | No_exn, Exn -> true
    | Eq, Any -> true
    | (I31 | Struct | Array), (Eq | Any) -> true
    | Type left_index, abstract ->
        let composite = (definition env left_index).composite in
        (match (composite, abstract) with
        | Composite_func _, Func -> true
        | (Composite_struct _ | Composite_array _), (Eq | Any) -> true
        | Composite_struct _, Struct -> true
        | Composite_array _, Array -> true
        | _ -> false)
        ||
        (match abstract with
        | Type right_index ->
            let rec reaches subtype =
              List.exists
                (fun super ->
                  super = right_index
                  || reaches (definition env super))
                subtype.supertypes
            in
            reaches (definition env left_index)
        | _ -> false)
    | _ -> false

let value_subtype env left right =
  match (left, right) with
  | Ref left, Ref right ->
      ((not left.nullable) || right.nullable)
      && heap_subtype env left.heap right.heap
  | _ -> value_equal left right

let storage_subtype env left right =
  match (left, right) with
  | Value left, Value right -> value_subtype env left right
  | _ -> storage_equal left right

let defaultable = function
  | Value (I32 | I64 | F64) | Packed _ -> true
  | Value (Ref reference) -> reference.nullable

let validate_value_type env upper_bound = function
  | I32 | I64 | F64 -> ()
  | Ref { heap = Type index; _ } ->
      let index = index_of_type index in
      if index < 0 || index >= upper_bound then
        invalidf "type reference %d is not visible in its recursive group" index
  | Ref _ -> ()

let validate_storage_type env upper_bound = function
  | Value value -> validate_value_type env upper_bound value
  | Packed _ -> ()

let validate_global_type env upper_bound global_type =
  validate_value_type env upper_bound global_type.global_value

let validate_limits context limits =
  check_u32 (context ^ " minimum") limits.min;
  Option.iter
    (fun maximum ->
      check_u32 (context ^ " maximum") maximum;
      if limits.min > maximum then invalidf "%s minimum exceeds its maximum" context)
    limits.max

let validate_table_type env upper_bound table_type =
  validate_limits "table" table_type.table_limits;
  validate_value_type env upper_bound (Ref table_type.table_element)

let validate_composite env upper_bound = function
  | Composite_func { params; results } ->
      check_vector env.limits "function parameters" params;
      check_vector env.limits "function results" results;
      List.iter (validate_value_type env upper_bound) params;
      List.iter (validate_value_type env upper_bound) results
  | Composite_struct fields ->
      check_vector env.limits "struct fields" fields;
      List.iter
        (fun field ->
          check_label env.limits "field label" field.field_label;
          validate_storage_type env upper_bound field.storage)
        fields
  | Composite_array field ->
      check_label env.limits "array field label" field.field_label;
      validate_storage_type env upper_bound field.storage

let validate_declared_super env current =
  List.iter
    (fun super_index ->
      let super = definition env super_index in
      if super.final then invalidf "declared supertype %d is final" (index_of_type super_index);
      match (current.composite, super.composite) with
      | Composite_func sub, Composite_func super_func ->
          if List.length sub.params <> List.length super_func.params
             || List.length sub.results <> List.length super_func.results then
            invalidf "function subtype arity differs from its supertype";
          List.iter2
            (fun sub_param super_param ->
              if not (value_subtype env super_param sub_param) then
                invalidf "function subtype violates parameter contravariance")
            sub.params super_func.params;
          List.iter2
            (fun sub_result super_result ->
              if not (value_subtype env sub_result super_result) then
                invalidf "function subtype violates result covariance")
            sub.results super_func.results
      | Composite_struct sub, Composite_struct super_struct ->
          if List.length sub < List.length super_struct then
            invalidf "struct subtype drops a supertype field";
          List.iter2
            (fun sub_field super_field ->
              if sub_field.mutable_ <> super_field.mutable_ then
                invalidf "struct subtype changes field mutability";
              let compatible =
                if sub_field.mutable_ then storage_equal sub_field.storage super_field.storage
                else storage_subtype env sub_field.storage super_field.storage
              in
              if not compatible then invalidf "struct subtype changes a field representation")
            (List.filteri (fun index _ -> index < List.length super_struct) sub)
            super_struct
      | Composite_array sub, Composite_array super_array ->
          if sub.mutable_ <> super_array.mutable_ then
            invalidf "array subtype changes element mutability";
          let compatible =
            if sub.mutable_ then storage_equal sub.storage super_array.storage
            else storage_subtype env sub.storage super_array.storage
          in
          if not compatible then invalidf "array subtype changes its element representation"
      | _ -> invalidf "declared subtype changes its composite kind")
    current.supertypes

let make_env limits module_ =
  let types = List.concat (List.map (fun (Rec_type group) -> group) module_.types) in
  let func_imports =
    filter_desc module_.imports (fun import -> func_import import.import_desc)
  in
  let table_imports =
    filter_desc module_.imports (fun import -> table_import import.import_desc)
  in
  let global_imports =
    filter_desc module_.imports (fun import -> global_import import.import_desc)
  in
  let tag_imports =
    filter_desc module_.imports (fun import -> tag_import import.import_desc)
  in
  {
    limits;
    module_;
    types_flat = Array.of_list types;
    func_types =
      Array.of_list
        (func_imports @ List.map (fun function_ -> function_.function_type) module_.functions);
    globals_flat =
      Array.of_list
        (global_imports @ List.map (fun global -> global.global_type) module_.globals);
    tables_flat =
      Array.of_list
        (table_imports @ List.map (fun table -> table.table_type) module_.tables);
    tags_flat = Array.of_list (tag_imports @ List.map (fun tag -> tag.tag_type) module_.tags);
    imported_global_count = List.length global_imports;
  }

let validate_types env =
  check_vector env.limits "type groups" env.module_.types;
  if Array.length env.types_flat > env.limits.max_entities then
    invalidf "too many types";
  let group_start = ref 0 in
  List.iter
    (fun (Rec_type group) ->
      if group = [] then invalidf "an empty recursive type group is malformed";
      check_vector env.limits "recursive type group" group;
      let group_end = !group_start + List.length group in
      List.iter
        (fun current ->
          check_label env.limits "type label" current.type_label;
          validate_composite env group_end current.composite;
          List.iter
            (fun super ->
              ignore (type_index env super);
              if index_of_type super >= !group_start then
                invalidf "a declared supertype must precede its recursive group")
            current.supertypes;
          validate_declared_super env current)
        group;
      group_start := group_end)
    env.module_.types

let validate_imports env =
  check_vector env.limits "imports" env.module_.imports;
  List.iteri
    (fun index import ->
      let context = Printf.sprintf "import %d" index in
      check_required_name env.limits (context ^ " module") import.import_module;
      check_required_name env.limits (context ^ " name") import.import_name;
      check_label env.limits (context ^ " debug label") import.import_label;
      let upper_bound = Array.length env.types_flat in
      match import.import_desc with
      | Import_func type_index ->
          (match (definition env type_index).composite with
          | Composite_func _ -> ()
          | _ -> invalidf "%s does not reference a function type" context)
      | Import_global global_type -> validate_global_type env upper_bound global_type
      | Import_table table_type -> validate_table_type env upper_bound table_type
      | Import_tag type_index ->
          (match (definition env type_index).composite with
          | Composite_func signature when signature.results = [] -> ()
          | Composite_func _ -> invalidf "%s tag type has results" context
          | _ -> invalidf "%s does not reference a function type" context))
    env.module_.imports

type operand = Unknown | Known of value_type

type control_kind = Function_frame | Block_frame | Loop_frame

type control_frame = {
  kind : control_kind;
  label_types : value_type list;
  end_types : value_type list;
  height : int;
  mutable unreachable : bool;
}

type state = {
  mutable stack : operand list;
  mutable stack_length : int;
  mutable controls : control_frame list;
  function_results : value_type list;
}

let current_frame state =
  match state.controls with
  | [] -> invalidf "internal control stack underflow"
  | frame :: _ -> frame

let push state value =
  state.stack <- Known value :: state.stack;
  state.stack_length <- state.stack_length + 1

let push_many state values = List.iter (push state) values

let pop state =
  let frame = current_frame state in
  if state.stack_length > frame.height then
    match state.stack with
    | value :: rest ->
        state.stack <- rest;
        state.stack_length <- state.stack_length - 1;
        value
    | [] -> invalidf "internal operand stack mismatch"
  else if frame.unreachable && state.stack_length = frame.height then Unknown
  else invalidf "operand stack underflow"

let pop_expect env state expected =
  match pop state with
  | Unknown -> ()
  | Known actual ->
      if not (value_subtype env actual expected) then (
        let description = function
          | I32 -> "i32"
          | I64 -> "i64"
          | F64 -> "f64"
          | Ref { nullable; heap } ->
              Printf.sprintf "ref %s %s" (if nullable then "null" else "non-null")
                (match heap with
                | Type (Type_index index) -> "type " ^ string_of_int index
                | Any -> "any" | Eq -> "eq" | I31 -> "i31"
                | Struct -> "struct" | Array -> "array" | Func -> "func"
                | Exn -> "exn" | None_heap -> "none"
                | No_func -> "nofunc" | No_exn -> "noexn")
        in
        invalidf "operand type mismatch: expected %s, got %s"
          (description expected) (description actual))

let pop_many env state expected =
  List.iter (fun value -> pop_expect env state value) (List.rev expected)

let mark_unreachable state =
  let frame = current_frame state in
  let rec drop count values =
    if count = 0 then values
    else
      match values with
      | [] -> invalidf "internal operand stack mismatch"
      | _ :: rest -> drop (count - 1) rest
  in
  state.stack <- drop (state.stack_length - frame.height) state.stack;
  state.stack_length <- frame.height;
  frame.unreachable <- true

let finish_frame env state frame =
  pop_many env state frame.end_types;
  if state.stack_length <> frame.height then
    invalidf "control construct leaves unexpected operand values: kind %d, height %d, stack %d, results %d"
      (match frame.kind with Function_frame -> 0 | Block_frame -> 1 | Loop_frame -> 2)
      frame.height state.stack_length (List.length frame.end_types)

let block_signature env = function
  | Block_empty -> ([], [])
  | Block_value value ->
      validate_value_type env (Array.length env.types_flat) value;
      ([], [ value ])
  | Block_type type_index ->
      (match (definition env type_index).composite with
      | Composite_func signature ->
          validate_composite env (Array.length env.types_flat)
            (Composite_func signature);
          (signature.params, signature.results)
      | _ -> invalidf "block type must name a function type")

let lookup_local locals index =
  if index < 0 then invalidf "negative local index %d" index;
  match List.nth_opt locals index with
  | Some value -> value
  | None -> invalidf "local index %d is out of range" index

let lookup_label state depth =
  if depth < 0 then invalidf "negative label depth %d" depth;
  match List.nth_opt state.controls depth with
  | Some frame -> frame
  | None -> invalidf "label depth %d is out of range" depth

let check_tail_results env expected actual =
  if List.length expected <> List.length actual then
    invalidf "tail-call result arity differs from the caller";
  List.iter2
    (fun actual_type expected_type ->
      if not (value_subtype env actual_type expected_type) then
        invalidf "tail-call result is incompatible with the caller")
    actual expected

let struct_fields env type_index =
  match (definition env type_index).composite with
  | Composite_struct fields -> fields
  | _ -> invalidf "type %d is not a struct" (index_of_type type_index)

let array_field env type_index =
  match (definition env type_index).composite with
  | Composite_array field -> field
  | _ -> invalidf "type %d is not an array" (index_of_type type_index)

let struct_field env type_index index =
  let fields = struct_fields env type_index in
  if index < 0 then invalidf "negative struct field index";
  match List.nth_opt fields index with
  | Some field -> field
  | None -> invalidf "struct field index %d is out of range" index

let storage_operand = function
  | Value value -> value
  | Packed (I8 | I16) -> I32

let validate_catches env state catches =
  check_vector env.limits "try_table catches" catches;
  List.iter
    (fun catch ->
      let target = lookup_label state catch.catch_label in
      let signature = tag_signature env catch.catch_tag in
      let actual = signature.params @ if catch.catch_ref then [ nullable Exn ] else [] in
      if List.length actual <> List.length target.label_types then
        invalidf "catch payload does not match its target label arity";
      List.iter2
        (fun payload target_type ->
          if not (value_subtype env payload target_type) then
            invalidf "catch payload does not match its target label type")
        actual target.label_types)
    catches

let rec validate_instruction env locals state depth instruction =
  if depth > env.limits.max_control_depth then
    invalidf "control nesting exceeds the configured bound";
  let binary operand result =
    pop_expect env state operand;
    pop_expect env state operand;
    push state result
  in
  let unary operand result =
    pop_expect env state operand;
    push state result
  in
  let run_frame kind params results body =
    let outer_controls = state.controls in
    let entry_stack = state.stack in
    let entry_length = state.stack_length in
    let frame =
      {
        kind;
        label_types = (match kind with Loop_frame -> params | _ -> results);
        end_types = results;
        height = entry_length;
        unreachable = false;
      }
    in
    state.controls <- frame :: outer_controls;
    push_many state params;
    List.iter (validate_instruction env locals state (depth + 1)) body;
    finish_frame env state frame;
    state.controls <- outer_controls;
    state.stack <- entry_stack;
    state.stack_length <- entry_length;
    push_many state results
  in
  match instruction with
  | Unreachable -> mark_unreachable state
  | Nop -> ()
  | Drop -> ignore (pop state)
  | Select value ->
      validate_value_type env (Array.length env.types_flat) value;
      pop_expect env state I32;
      pop_expect env state value;
      pop_expect env state value;
      push state value
  | Debug (label, nested) ->
      check_required_name env.limits "debug label" label;
      validate_instruction env locals state (depth + 1) nested
  | Block (block_type, body) | Loop (block_type, body) ->
      let params, results = block_signature env block_type in
      pop_many env state params;
      let kind = (match instruction with Loop _ -> Loop_frame | _ -> Block_frame) in
      run_frame kind params results body
  | If (block_type, then_body, else_body) ->
      let params, results = block_signature env block_type in
      pop_expect env state I32;
      pop_many env state params;
      let entry_stack = state.stack in
      let entry_length = state.stack_length in
      run_frame Block_frame params results then_body;
      state.stack <- entry_stack;
      state.stack_length <- entry_length;
      run_frame Block_frame params results else_body
  | Br depth_index ->
      let target = lookup_label state depth_index in
      pop_many env state target.label_types;
      mark_unreachable state
  | Br_if depth_index ->
      let target = lookup_label state depth_index in
      pop_expect env state I32;
      pop_many env state target.label_types;
      push_many state target.label_types
  | Return ->
      pop_many env state state.function_results;
      mark_unreachable state
  | Call function_index ->
      let signature = function_signature env function_index in
      pop_many env state signature.params;
      push_many state signature.results
  | Call_ref type_index ->
      (match (definition env type_index).composite with
      | Composite_func signature ->
          pop_expect env state (nullable (Type type_index));
          pop_many env state signature.params;
          push_many state signature.results
      | _ -> invalidf "call_ref type does not name a function")
  | Return_call function_index ->
      let signature = function_signature env function_index in
      check_tail_results env state.function_results signature.results;
      pop_many env state signature.params;
      mark_unreachable state
  | Return_call_ref type_index ->
      (match (definition env type_index).composite with
      | Composite_func signature ->
          check_tail_results env state.function_results signature.results;
          pop_expect env state (nullable (Type type_index));
          pop_many env state signature.params;
          mark_unreachable state
      | _ -> invalidf "return_call_ref type does not name a function")
  | Local_get index -> push state (lookup_local locals index)
  | Local_set index -> pop_expect env state (lookup_local locals index)
  | Local_tee index ->
      let value = lookup_local locals index in
      pop_expect env state value;
      push state value
  | Global_get index ->
      let (Global_index raw) = global_index env index in
      push state env.globals_flat.(raw).global_value
  | Global_set index ->
      let (Global_index raw) = global_index env index in
      let global_type = env.globals_flat.(raw) in
      if not global_type.global_mutable then invalidf "cannot set an immutable global";
      pop_expect env state global_type.global_value
  | Ref_func function_index ->
      let raw = index_of_func (func_index env function_index) in
      push state (non_null (Type env.func_types.(raw)))
  | I32_const _ -> push state I32
  | I64_const _ -> push state I64
  | F64_const _ -> push state F64
  | I32_unary _ -> unary I32 I32
  | I64_unary I64_eqz -> unary I64 I32
  | I64_unary _ -> unary I64 I64
  | F64_unary _ -> unary F64 F64
  | I32_binary _ -> binary I32 I32
  | I64_binary operation ->
      let result =
        match operation with
        | I64_eq | I64_ne | I64_lt_s | I64_lt_u | I64_gt_s | I64_gt_u
        | I64_le_s | I64_le_u | I64_ge_s | I64_ge_u -> I32
        | _ -> I64
      in
      binary I64 result
  | F64_binary operation ->
      let result =
        match operation with
        | F64_eq | F64_ne | F64_lt | F64_gt | F64_le | F64_ge -> I32
        | _ -> F64
      in
      binary F64 result
  | Convert conversion ->
      let operand, result =
        match conversion with
        | I32_wrap_i64 -> (I64, I32)
        | I64_extend_i32_s | I64_extend_i32_u -> (I32, I64)
        | I32_trunc_f64_s | I32_trunc_f64_u -> (F64, I32)
        | I64_trunc_f64_s | I64_trunc_f64_u -> (F64, I64)
        | F64_convert_i32_s | F64_convert_i32_u -> (I32, F64)
        | F64_convert_i64_s | F64_convert_i64_u -> (I64, F64)
        | I64_reinterpret_f64 -> (F64, I64)
        | F64_reinterpret_i64 -> (I64, F64)
      in
      unary operand result
  | Struct_new type_index ->
      let fields = struct_fields env type_index in
      pop_many env state (List.map (fun field -> storage_operand field.storage) fields);
      push state (non_null (Type type_index))
  | Struct_new_default type_index ->
      let fields = struct_fields env type_index in
      if not (List.for_all (fun field -> defaultable field.storage) fields) then
        invalidf "struct.new_default has a non-defaultable field";
      push state (non_null (Type type_index))
  | Struct_get (type_index, field_index) ->
      let field = struct_field env type_index field_index in
      (match field.storage with
      | Value value ->
          pop_expect env state (nullable (Type type_index));
          push state value
      | Packed _ -> invalidf "struct.get requires an unpacked field")
  | Struct_get_packed (type_index, field_index, _) ->
      let field = struct_field env type_index field_index in
      (match field.storage with
      | Packed _ ->
          pop_expect env state (nullable (Type type_index));
          push state I32
      | Value _ -> invalidf "packed struct.get requires an i8/i16 field")
  | Struct_set (type_index, field_index) ->
      let field = struct_field env type_index field_index in
      if not field.mutable_ then invalidf "struct.set targets an immutable field";
      pop_expect env state (storage_operand field.storage);
      pop_expect env state (nullable (Type type_index))
  | Array_new type_index ->
      let field = array_field env type_index in
      pop_expect env state I32;
      pop_expect env state (storage_operand field.storage);
      push state (non_null (Type type_index))
  | Array_new_default type_index ->
      let field = array_field env type_index in
      if not (defaultable field.storage) then
        invalidf "array.new_default has a non-defaultable element";
      pop_expect env state I32;
      push state (non_null (Type type_index))
  | Array_get type_index ->
      let field = array_field env type_index in
      (match field.storage with
      | Value value ->
          pop_expect env state I32;
          pop_expect env state (nullable (Type type_index));
          push state value
      | Packed _ -> invalidf "array.get requires an unpacked element")
  | Array_get_packed (type_index, _) ->
      let field = array_field env type_index in
      (match field.storage with
      | Packed _ ->
          pop_expect env state I32;
          pop_expect env state (nullable (Type type_index));
          push state I32
      | Value _ -> invalidf "packed array.get requires an i8/i16 element")
  | Array_set type_index ->
      let field = array_field env type_index in
      if not field.mutable_ then invalidf "array.set targets an immutable array";
      pop_expect env state (storage_operand field.storage);
      pop_expect env state I32;
      pop_expect env state (nullable (Type type_index))
  | Array_len type_index ->
      ignore (array_field env type_index);
      pop_expect env state (nullable (Type type_index));
      push state I32
  | Ref_null heap ->
      validate_value_type env (Array.length env.types_flat) (Ref { nullable = true; heap });
      push state (nullable heap)
  | Ref_is_null ->
      (match pop state with
      | Unknown | Known (Ref _) -> ()
      | Known _ -> invalidf "ref.is_null requires a reference operand");
      push state I32
  | Ref_eq ->
      pop_expect env state (nullable Eq);
      pop_expect env state (nullable Eq);
      push state I32
  | Ref_as_non_null ->
      (match pop state with
      | Unknown -> push state (non_null Any)
      | Known (Ref { nullable; heap }) -> push state (non_null heap)
      | Known _ -> invalidf "ref.as_non_null requires a reference operand")
  | Ref_test target ->
      validate_value_type env (Array.length env.types_flat) (Ref target);
      (match pop state with
      | Unknown | Known (Ref _) -> ()
      | Known _ -> invalidf "ref.test requires a reference");
      push state I32
  | Ref_cast target ->
      validate_value_type env (Array.length env.types_flat) (Ref target);
      (match pop state with
      | Unknown | Known (Ref _) -> ()
      | Known _ -> invalidf "ref.cast requires a reference");
      push state (Ref target)
  | Ref_i31 -> unary I32 (non_null I31)
  | I31_get _ -> unary (nullable I31) I32
  | Throw tag ->
      let signature = tag_signature env tag in
      pop_many env state signature.params;
      mark_unreachable state
  | Throw_ref ->
      pop_expect env state (nullable Exn);
      mark_unreachable state
  | Try_table (block_type, catches, body) ->
      let params, results = block_signature env block_type in
      pop_many env state params;
      (* Catch depths address the context outside this try_table; ordinary
         branches in its body see the additional structured-control label. *)
      validate_catches env state catches;
      run_frame Block_frame params results body

let validate_function env index function_ =
  let params, results =
    match (definition env function_.function_type).composite with
    | Composite_func signature -> (signature.params, signature.results)
    | _ -> invalidf "function does not reference a function type"
  in
  check_label env.limits "function label" function_.function_label;
  check_vector env.limits "function locals" function_.function_locals;
  if List.length params + List.length function_.function_locals > env.limits.max_vector_length then
    invalidf "too many parameters and locals";
  List.iter
    (fun (label, value) ->
      check_label env.limits "local label" label;
      validate_value_type env (Array.length env.types_flat) value)
    function_.function_locals;
  let locals = params @ List.map snd function_.function_locals in
  let frame =
    {
      kind = Function_frame;
      label_types = results;
      end_types = results;
      height = 0;
      unreachable = false;
    }
  in
  let state =
    { stack = []; stack_length = 0; controls = [ frame ]; function_results = results }
  in
  try
    List.iteri
      (fun instruction_index instruction ->
        try validate_instruction env locals state 0 instruction
        with Invalid message ->
          raise (Invalid (Printf.sprintf "instruction %d: %s" instruction_index message)))
      function_.function_body;
    finish_frame env state frame
  with Invalid message ->
    let name = Option.fold ~none:"" ~some:(fun label -> " " ^ label) function_.function_label in
    raise (Invalid (Printf.sprintf "function %d%s: %s" index name message))

let const_expr_type env = function
  | Const_i32 _ -> I32
  | Const_i64 _ -> I64
  | Const_f64 _ -> F64
  | Const_ref_null heap ->
      validate_value_type env (Array.length env.types_flat)
        (Ref { nullable = true; heap });
      nullable heap
  | Const_ref_func function_index ->
      let raw = index_of_func (func_index env function_index) in
      non_null (Type env.func_types.(raw))
  | Const_global_get index ->
      let (Global_index raw) = global_index env index in
      if raw >= env.imported_global_count then
        invalidf "global.get in an initializer must reference an imported global";
      let global_type = env.globals_flat.(raw) in
      if global_type.global_mutable then
        invalidf "global.get in an initializer requires an immutable import";
      global_type.global_value

let validate_defined_entities env =
  let upper_bound = Array.length env.types_flat in
  check_vector env.limits "defined functions" env.module_.functions;
  check_vector env.limits "defined tables" env.module_.tables;
  check_vector env.limits "defined globals" env.module_.globals;
  check_vector env.limits "defined tags" env.module_.tags;
  let counts =
    [
      Array.length env.types_flat;
      Array.length env.func_types;
      Array.length env.globals_flat;
      Array.length env.tables_flat;
      Array.length env.tags_flat;
    ]
  in
  List.iter
    (fun count -> if count > env.limits.max_entities then invalidf "entity count exceeds its bound")
    counts;
  List.iter
    (fun table ->
      check_label env.limits "table label" table.table_label;
      validate_table_type env upper_bound table.table_type;
      if not table.table_type.table_element.nullable then
        invalidf "a defined table needs a nullable element type without an initializer")
    env.module_.tables;
  List.iter
    (fun global ->
      check_label env.limits "global label" global.global_label;
      validate_global_type env upper_bound global.global_type;
      let actual = const_expr_type env global.global_init in
      if not (value_subtype env actual global.global_type.global_value) then
        invalidf "global initializer type mismatch")
    env.module_.globals;
  List.iter
    (fun tag ->
      check_label env.limits "tag label" tag.tag_label;
      match (definition env tag.tag_type).composite with
      | Composite_func signature when signature.results = [] -> ()
      | Composite_func _ -> invalidf "defined tag type has results"
      | _ -> invalidf "defined tag does not reference a function type")
    env.module_.tags;
  List.iteri (validate_function env) env.module_.functions

let validate_exports env =
  check_vector env.limits "exports" env.module_.exports;
  let names = Hashtbl.create 17 in
  List.iter
    (fun export ->
      check_required_name env.limits "export name" export.export_name;
      if Hashtbl.mem names export.export_name then
        invalidf "duplicate export name %S" export.export_name;
      Hashtbl.add names export.export_name ();
      match export.export_desc with
      | Export_func index -> ignore (func_index env index)
      | Export_global index -> ignore (global_index env index)
      | Export_table index -> ignore (table_index env index)
      | Export_tag index -> ignore (tag_index env index))
    env.module_.exports

let validate_exn ?(limits = default_limits) module_ =
  if limits.max_entities < 0 || limits.max_vector_length < 0
     || limits.max_name_bytes < 0 || limits.max_body_bytes < 0
     || limits.max_module_bytes < 0 || limits.max_control_depth < 0 then
    invalidf "validation limits must be nonnegative";
  let env = make_env limits module_ in
  validate_types env;
  validate_imports env;
  validate_defined_entities env;
  validate_exports env

let validate ?(limits = default_limits) module_ =
  try Ok (validate_exn ~limits module_) with Invalid message -> Error message

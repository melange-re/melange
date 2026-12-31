open Ast

let add_byte buffer value = Buffer.add_char buffer (Char.chr (value land 0xff))
let failf = Validate.invalidf

let add_unsigned ~bits buffer value =
  if bits < 1 || bits > 64 then failf "invalid unsigned LEB width";
  let bounded_max =
    if bits = 64 then None else Some (Int64.sub (Int64.shift_left 1L bits) 1L)
  in
  if value < 0L || (match bounded_max with Some maximum -> value > maximum | None -> false) then
    failf "unsigned LEB%d operand is out of range" bits;
  let rec emit remaining =
    let byte = Int64.to_int (Int64.logand remaining 0x7fL) in
    let next = Int64.shift_right_logical remaining 7 in
    if next = 0L then add_byte buffer byte
    else (
      add_byte buffer (byte lor 0x80);
      emit next)
  in
  emit value

let add_signed ~bits buffer value =
  if bits < 1 || bits > 64 then failf "invalid signed LEB width";
  if bits < 64 then (
    let minimum = Int64.neg (Int64.shift_left 1L (bits - 1)) in
    let maximum = Int64.sub (Int64.shift_left 1L (bits - 1)) 1L in
    if value < minimum || value > maximum then
      failf "signed LEB%d operand is out of range" bits);
  let rec emit remaining =
    let byte = Int64.to_int (Int64.logand remaining 0x7fL) in
    let next = Int64.shift_right remaining 7 in
    let done_ =
      (next = 0L && byte land 0x40 = 0) || (next = -1L && byte land 0x40 <> 0)
    in
    if done_ then add_byte buffer byte
    else (
      add_byte buffer (byte lor 0x80);
      emit next)
  in
  emit value

let unsigned_leb128 ~bits value =
  let buffer = Buffer.create 10 in
  add_unsigned ~bits buffer value;
  Buffer.contents buffer

let signed_leb128 ~bits value =
  let buffer = Buffer.create 10 in
  add_signed ~bits buffer value;
  Buffer.contents buffer

let add_u32 buffer value = add_unsigned ~bits:32 buffer value
let add_index buffer index = if index < 0 then failf "negative entity index" else add_u32 buffer (Int64.of_int index)
let add_string buffer text = Buffer.add_string buffer text

let add_name buffer text =
  add_u32 buffer (Int64.of_int (String.length text));
  add_string buffer text

let add_vector buffer values encode =
  add_u32 buffer (Int64.of_int (List.length values));
  List.iter (encode buffer) values

let add_type_index buffer (Type_index index) = add_index buffer index
let add_func_index buffer (Func_index index) = add_index buffer index
let add_global_index buffer (Global_index index) = add_index buffer index
let add_table_index buffer (Table_index index) = add_index buffer index
let add_tag_index buffer (Tag_index index) = add_index buffer index

let abstract_heap_code = function
  | Func -> 0x70
  | Any -> 0x6e
  | Eq -> 0x6d
  | I31 -> 0x6c
  | Struct -> 0x6b
  | Array -> 0x6a
  | Exn -> 0x69
  | No_exn -> 0x68
  | None_heap -> 0x71
  | No_func -> 0x73
  | Type _ -> failf "internal concrete heap type"

let add_heap_type buffer = function
  | Type (Type_index index) -> add_signed ~bits:33 buffer (Int64.of_int index)
  | abstract -> add_byte buffer (abstract_heap_code abstract)

let add_ref_type buffer { nullable; heap } =
  let shorthand =
    if nullable then
      match heap with
      | Func | Any | Eq | I31 | Struct | Array | Exn -> Some (abstract_heap_code heap)
      | _ -> None
    else None
  in
  match shorthand with
  | Some code -> add_byte buffer code
  | None ->
      add_byte buffer (if nullable then 0x63 else 0x64);
      add_heap_type buffer heap

let add_value_type buffer = function
  | I32 -> add_byte buffer 0x7f
  | I64 -> add_byte buffer 0x7e
  | F64 -> add_byte buffer 0x7c
  | Ref reference -> add_ref_type buffer reference

let add_storage_type buffer = function
  | Value value -> add_value_type buffer value
  | Packed I8 -> add_byte buffer 0x78
  | Packed I16 -> add_byte buffer 0x77

let add_field buffer field =
  add_storage_type buffer field.storage;
  add_byte buffer (if field.mutable_ then 1 else 0)

let add_composite buffer = function
  | Composite_func { params; results } ->
      add_byte buffer 0x60;
      add_vector buffer params add_value_type;
      add_vector buffer results add_value_type
  | Composite_struct fields ->
      add_byte buffer 0x5f;
      add_vector buffer fields add_field
  | Composite_array field ->
      add_byte buffer 0x5e;
      add_field buffer field

let add_subtype buffer subtype =
  if not subtype.final || subtype.supertypes <> [] then (
    add_byte buffer (if subtype.final then 0x4f else 0x50);
    add_vector buffer subtype.supertypes add_type_index);
  add_composite buffer subtype.composite

let add_type_group buffer (Rec_type group) =
  add_byte buffer 0x4e;
  add_vector buffer group add_subtype

let add_limits buffer limits =
  match limits.max with
  | None ->
      add_byte buffer 0x00;
      add_unsigned ~bits:32 buffer limits.min
  | Some maximum ->
      add_byte buffer 0x01;
      add_unsigned ~bits:32 buffer limits.min;
      add_unsigned ~bits:32 buffer maximum

let add_global_type buffer global_type =
  add_value_type buffer global_type.global_value;
  add_byte buffer (if global_type.global_mutable then 1 else 0)

let add_table_type buffer table_type =
  add_ref_type buffer table_type.table_element;
  add_limits buffer table_type.table_limits

let add_block_type buffer = function
  | Block_empty -> add_byte buffer 0x40
  | Block_value value -> add_value_type buffer value
  | Block_type (Type_index index) -> add_signed ~bits:33 buffer (Int64.of_int index)

let add_i64_le buffer value =
  for shift = 0 to 7 do
    add_byte buffer (Int64.to_int (Int64.shift_right_logical value (shift * 8)))
  done

let i32_unary_opcode = function
  | I32_eqz -> 0x45 | I32_clz -> 0x67 | I32_ctz -> 0x68 | I32_popcnt -> 0x69
let i64_unary_opcode = function
  | I64_eqz -> 0x50 | I64_clz -> 0x79 | I64_ctz -> 0x7a | I64_popcnt -> 0x7b
let f64_unary_opcode = function
  | F64_abs -> 0x99 | F64_neg -> 0x9a | F64_ceil -> 0x9b | F64_floor -> 0x9c
  | F64_trunc -> 0x9d | F64_nearest -> 0x9e | F64_sqrt -> 0x9f

let i32_binary_opcode = function
  | I32_eq -> 0x46 | I32_ne -> 0x47 | I32_lt_s -> 0x48 | I32_lt_u -> 0x49
  | I32_gt_s -> 0x4a | I32_gt_u -> 0x4b | I32_le_s -> 0x4c | I32_le_u -> 0x4d
  | I32_ge_s -> 0x4e | I32_ge_u -> 0x4f | I32_add -> 0x6a | I32_sub -> 0x6b
  | I32_mul -> 0x6c | I32_div_s -> 0x6d | I32_div_u -> 0x6e | I32_rem_s -> 0x6f
  | I32_rem_u -> 0x70 | I32_and -> 0x71 | I32_or -> 0x72 | I32_xor -> 0x73
  | I32_shl -> 0x74 | I32_shr_s -> 0x75 | I32_shr_u -> 0x76
  | I32_rotl -> 0x77 | I32_rotr -> 0x78

let i64_binary_opcode = function
  | I64_eq -> 0x51 | I64_ne -> 0x52 | I64_lt_s -> 0x53 | I64_lt_u -> 0x54
  | I64_gt_s -> 0x55 | I64_gt_u -> 0x56 | I64_le_s -> 0x57 | I64_le_u -> 0x58
  | I64_ge_s -> 0x59 | I64_ge_u -> 0x5a | I64_add -> 0x7c | I64_sub -> 0x7d
  | I64_mul -> 0x7e | I64_div_s -> 0x7f | I64_div_u -> 0x80 | I64_rem_s -> 0x81
  | I64_rem_u -> 0x82 | I64_and -> 0x83 | I64_or -> 0x84 | I64_xor -> 0x85
  | I64_shl -> 0x86 | I64_shr_s -> 0x87 | I64_shr_u -> 0x88
  | I64_rotl -> 0x89 | I64_rotr -> 0x8a

let f64_binary_opcode = function
  | F64_eq -> 0x61 | F64_ne -> 0x62 | F64_lt -> 0x63 | F64_gt -> 0x64
  | F64_le -> 0x65 | F64_ge -> 0x66 | F64_add -> 0xa0 | F64_sub -> 0xa1
  | F64_mul -> 0xa2 | F64_div -> 0xa3 | F64_min -> 0xa4 | F64_max -> 0xa5
  | F64_copysign -> 0xa6

let conversion_opcode = function
  | I32_wrap_i64 -> 0xa7 | I32_trunc_f64_s -> 0xaa | I32_trunc_f64_u -> 0xab
  | I64_extend_i32_s -> 0xac | I64_extend_i32_u -> 0xad
  | I64_trunc_f64_s -> 0xb0 | I64_trunc_f64_u -> 0xb1
  | F64_convert_i32_s -> 0xb7 | F64_convert_i32_u -> 0xb8
  | F64_convert_i64_s -> 0xb9 | F64_convert_i64_u -> 0xba
  | I64_reinterpret_f64 -> 0xbd | F64_reinterpret_i64 -> 0xbf

let add_gc buffer opcode = add_byte buffer 0xfb; add_byte buffer opcode

let rec add_instruction buffer instruction =
  let opcode value = add_byte buffer value in
  match instruction with
  | Unreachable -> opcode 0x00
  | Nop -> opcode 0x01
  | Drop -> opcode 0x1a
  | Select value -> add_byte buffer 0x1c; add_vector buffer [ value ] add_value_type
  | Debug (_, nested) -> add_instruction buffer nested
  | Block (block_type, body) ->
      opcode 0x02; add_block_type buffer block_type;
      List.iter (add_instruction buffer) body; opcode 0x0b
  | Loop (block_type, body) ->
      opcode 0x03; add_block_type buffer block_type;
      List.iter (add_instruction buffer) body; opcode 0x0b
  | If (block_type, then_body, else_body) ->
      opcode 0x04; add_block_type buffer block_type;
      List.iter (add_instruction buffer) then_body;
      opcode 0x05;
      List.iter (add_instruction buffer) else_body;
      opcode 0x0b
  | Br depth -> opcode 0x0c; add_index buffer depth
  | Br_if depth -> opcode 0x0d; add_index buffer depth
  | Return -> opcode 0x0f
  | Call index -> opcode 0x10; add_func_index buffer index
  | Return_call index -> opcode 0x12; add_func_index buffer index
  | Call_ref type_index -> opcode 0x14; add_type_index buffer type_index
  | Return_call_ref type_index -> opcode 0x15; add_type_index buffer type_index
  | Local_get index -> opcode 0x20; add_index buffer index
  | Local_set index -> opcode 0x21; add_index buffer index
  | Local_tee index -> opcode 0x22; add_index buffer index
  | Global_get index -> opcode 0x23; add_global_index buffer index
  | Global_set index -> opcode 0x24; add_global_index buffer index
  | Ref_func index -> opcode 0xd2; add_func_index buffer index
  | I32_const value -> opcode 0x41; add_signed ~bits:32 buffer (Int64.of_int32 value)
  | I64_const value -> opcode 0x42; add_signed ~bits:64 buffer value
  | F64_const bits -> opcode 0x44; add_i64_le buffer bits
  | I32_unary operation -> opcode (i32_unary_opcode operation)
  | I64_unary operation -> opcode (i64_unary_opcode operation)
  | F64_unary operation -> opcode (f64_unary_opcode operation)
  | I32_binary operation -> opcode (i32_binary_opcode operation)
  | I64_binary operation -> opcode (i64_binary_opcode operation)
  | F64_binary operation -> opcode (f64_binary_opcode operation)
  | Convert conversion -> opcode (conversion_opcode conversion)
  | Struct_new type_index -> add_gc buffer 0x00; add_type_index buffer type_index
  | Struct_new_default type_index -> add_gc buffer 0x01; add_type_index buffer type_index
  | Struct_get (type_index, field) ->
      add_gc buffer 0x02; add_type_index buffer type_index; add_index buffer field
  | Struct_get_packed (type_index, field, signed) ->
      add_gc buffer (if signed then 0x03 else 0x04);
      add_type_index buffer type_index; add_index buffer field
  | Struct_set (type_index, field) ->
      add_gc buffer 0x05; add_type_index buffer type_index; add_index buffer field
  | Array_new type_index -> add_gc buffer 0x06; add_type_index buffer type_index
  | Array_new_default type_index -> add_gc buffer 0x07; add_type_index buffer type_index
  | Array_get type_index -> add_gc buffer 0x0b; add_type_index buffer type_index
  | Array_get_packed (type_index, signed) ->
      add_gc buffer (if signed then 0x0c else 0x0d); add_type_index buffer type_index
  | Array_set type_index -> add_gc buffer 0x0e; add_type_index buffer type_index
  | Array_len _type_index -> add_gc buffer 0x0f
  | Ref_null heap -> opcode 0xd0; add_heap_type buffer heap
  | Ref_is_null -> opcode 0xd1
  | Ref_eq -> opcode 0xd3
  | Ref_as_non_null -> opcode 0xd4
  | Ref_test { nullable; heap } ->
      add_gc buffer (if nullable then 0x15 else 0x14); add_heap_type buffer heap
  | Ref_cast { nullable; heap } ->
      add_gc buffer (if nullable then 0x17 else 0x16); add_heap_type buffer heap
  | Ref_i31 -> add_gc buffer 0x1c
  | I31_get signed -> add_gc buffer (if signed then 0x1d else 0x1e)
  | Throw tag -> opcode 0x08; add_tag_index buffer tag
  | Throw_ref -> opcode 0x0a
  | Try_table (block_type, catches, body) ->
      opcode 0x1f;
      add_block_type buffer block_type;
      add_vector buffer catches (fun buffer catch ->
          add_byte buffer (if catch.catch_ref then 0x01 else 0x00);
          add_tag_index buffer catch.catch_tag;
          add_index buffer catch.catch_label);
      List.iter (add_instruction buffer) body;
      opcode 0x0b

let add_const_expr buffer expression =
  let opcode value = add_byte buffer value in
  (match expression with
  | Const_i32 value -> opcode 0x41; add_signed ~bits:32 buffer (Int64.of_int32 value)
  | Const_i64 value -> opcode 0x42; add_signed ~bits:64 buffer value
  | Const_f64 bits -> opcode 0x44; add_i64_le buffer bits
  | Const_ref_null heap -> opcode 0xd0; add_heap_type buffer heap
  | Const_ref_func index -> opcode 0xd2; add_func_index buffer index
  | Const_global_get index -> opcode 0x23; add_global_index buffer index);
  opcode 0x0b

let local_runs locals =
  let rec count_run value count = function
    | (_, next) :: rest when next = value -> count_run value (count + 1) rest
    | rest -> (count, rest)
  in
  let rec gather acc = function
    | [] -> List.rev acc
    | (_, value) :: rest ->
        let count, remaining = count_run value 1 rest in
        gather ((count, value) :: acc) remaining
  in
  gather [] locals

let add_body buffer function_ =
  let body = Buffer.create 128 in
  add_vector body (local_runs function_.function_locals) (fun buffer (count, value) ->
      add_index buffer count;
      add_value_type buffer value);
  List.iter (add_instruction body) function_.function_body;
  add_byte body 0x0b;
  let encoded = Buffer.contents body in
  add_u32 buffer (Int64.of_int (String.length encoded));
  add_string buffer encoded

let add_import buffer import =
  add_name buffer import.import_module;
  add_name buffer import.import_name;
  match import.import_desc with
  | Import_func type_index -> add_byte buffer 0x00; add_type_index buffer type_index
  | Import_table table_type -> add_byte buffer 0x01; add_table_type buffer table_type
  | Import_global global_type -> add_byte buffer 0x03; add_global_type buffer global_type
  | Import_tag type_index ->
      add_byte buffer 0x04;
      add_byte buffer 0x00;
      add_type_index buffer type_index

let add_export buffer export =
  add_name buffer export.export_name;
  match export.export_desc with
  | Export_func index -> add_byte buffer 0x00; add_func_index buffer index
  | Export_table index -> add_byte buffer 0x01; add_table_index buffer index
  | Export_global index -> add_byte buffer 0x03; add_global_index buffer index
  | Export_tag index -> add_byte buffer 0x04; add_tag_index buffer index

let add_section buffer section_id payload =
  if Buffer.length payload > 0 then (
    add_byte buffer section_id;
    add_u32 buffer (Int64.of_int (Buffer.length payload));
    add_string buffer (Buffer.contents payload))

let section section_id encode =
  let payload = Buffer.create 128 in
  encode payload;
  (section_id, payload)

let referenced_functions module_ =
  let seen = Hashtbl.create 17 in
  let reversed = ref [] in
  let declare ((Func_index raw) as index) =
    if not (Hashtbl.mem seen raw) then (
      Hashtbl.add seen raw ();
      reversed := index :: !reversed)
  in
  let rec instruction = function
    | Ref_func index -> declare index
    | Debug (_, nested) -> instruction nested
    | Block (_, body) | Loop (_, body) | Try_table (_, _, body) -> List.iter instruction body
    | If (_, then_body, else_body) -> List.iter instruction then_body; List.iter instruction else_body
    | _ -> ()
  in
  List.iter
    (fun global ->
      match global.global_init with Const_ref_func index -> declare index | _ -> ())
    module_.globals;
  List.iter (fun function_ -> List.iter instruction function_.function_body) module_.functions;
  List.rev !reversed

let add_name_subsection buffer subsection entries encode =
  if entries <> [] then (
    let payload = Buffer.create 64 in
    add_vector payload entries encode;
    add_byte buffer subsection;
    add_u32 buffer (Int64.of_int (Buffer.length payload));
    add_string buffer (Buffer.contents payload))

let direct_named_items get_label items =
  List.filter_mapi (fun index item -> Option.map (fun text -> (index, text)) (get_label item)) items

let add_standard_names module_ imported_func_count imported_table_count imported_global_count imported_tag_count buffer =
  let flattened_types = List.concat (List.map (fun (Rec_type group) -> group) module_.types) in
  let parameter_count (Type_index index) =
    match (List.nth flattened_types index).composite with
    | Composite_func signature -> List.length signature.params
    | _ -> 0
  in
  let func_import_labels =
    List.filter_map
      (fun import ->
        match import.import_desc with Import_func _ -> Some import.import_label | _ -> None)
      module_.imports
  in
  let table_import_labels =
    List.filter_map
      (fun import ->
        match import.import_desc with Import_table _ -> Some import.import_label | _ -> None)
      module_.imports
  in
  let global_import_labels =
    List.filter_map
      (fun import ->
        match import.import_desc with Import_global _ -> Some import.import_label | _ -> None)
      module_.imports
  in
  let tag_import_labels =
    List.filter_map
      (fun import ->
        match import.import_desc with Import_tag _ -> Some import.import_label | _ -> None)
      module_.imports
  in
  let filter_indexed offset labels =
    List.filter_mapi (fun index label -> Option.map (fun text -> (offset + index, text)) label) labels
  in
  add_name_subsection buffer 1
    (filter_indexed 0 func_import_labels
    @ List.filter_mapi
        (fun index function_ -> Option.map (fun text -> (imported_func_count + index, text)) function_.function_label)
        module_.functions)
    (fun buffer (index, text) -> add_index buffer index; add_name buffer text);
  let local_entries =
    List.filter_mapi
      (fun function_index function_ ->
        let offset = parameter_count function_.function_type in
        let names =
          List.filter_mapi
            (fun index (label, _) -> Option.map (fun text -> (offset + index, text)) label)
            function_.function_locals
        in
        if names = [] then None else Some (imported_func_count + function_index, names))
      module_.functions
  in
  add_name_subsection buffer 2 local_entries (fun buffer (function_index, names) ->
      add_index buffer function_index;
      add_vector buffer names (fun buffer (local_index, text) -> add_index buffer local_index; add_name buffer text));
  let flattened_types = List.concat (List.map (fun (Rec_type group) -> group) module_.types) in
  add_name_subsection buffer 4
    (direct_named_items (fun subtype -> subtype.type_label) flattened_types)
    (fun buffer (index, text) -> add_index buffer index; add_name buffer text);
  add_name_subsection buffer 5
    (filter_indexed 0 table_import_labels
    @ List.filter_mapi
        (fun index table -> Option.map (fun text -> (imported_table_count + index, text)) table.table_label)
        module_.tables)
    (fun buffer (index, text) -> add_index buffer index; add_name buffer text);
  add_name_subsection buffer 7
    (filter_indexed 0 global_import_labels
    @ List.filter_mapi
        (fun index global -> Option.map (fun text -> (imported_global_count + index, text)) global.global_label)
        module_.globals)
    (fun buffer (index, text) -> add_index buffer index; add_name buffer text);
  let field_entries =
    List.filter_mapi
      (fun type_index subtype ->
        match subtype.composite with
        | Composite_struct fields ->
            let names =
              List.filter_mapi (fun index field -> Option.map (fun text -> (index, text)) field.field_label) fields
            in
            if names = [] then None else Some (type_index, names)
        | Composite_array field ->
            Option.map (fun text -> (type_index, [ (0, text) ])) field.field_label
        | Composite_func _ -> None)
      flattened_types
  in
  add_name_subsection buffer 10 field_entries (fun buffer (type_index, names) ->
      add_index buffer type_index;
      add_vector buffer names (fun buffer (field_index, text) -> add_index buffer field_index; add_name buffer text));
  add_name_subsection buffer 11
    (filter_indexed 0 tag_import_labels
    @ List.filter_mapi
        (fun index tag -> Option.map (fun text -> (imported_tag_count + index, text)) tag.tag_label)
        module_.tags)
    (fun buffer (index, text) -> add_index buffer index; add_name buffer text)

let encode_validated ?(limits = Validate.default_limits) module_ =
  let (limits : Validate.limits) = limits in
  let imported_func_count =
    List.length (List.filter (fun import -> match import.import_desc with Import_func _ -> true | _ -> false) module_.imports)
  in
  let imported_table_count =
    List.length (List.filter (fun import -> match import.import_desc with Import_table _ -> true | _ -> false) module_.imports)
  in
  let imported_global_count =
    List.length (List.filter (fun import -> match import.import_desc with Import_global _ -> true | _ -> false) module_.imports)
  in
  let imported_tag_count =
    List.length (List.filter (fun import -> match import.import_desc with Import_tag _ -> true | _ -> false) module_.imports)
  in
  let buffer = Buffer.create 1024 in
  add_string buffer "\x00\x61\x73\x6d\x01\x00\x00\x00";
  let emit (section_id, payload) = add_section buffer section_id payload in
  if module_.types <> [] then
    emit (section 1 (fun payload -> add_vector payload module_.types add_type_group));
  if module_.imports <> [] then emit (section 2 (fun payload -> add_vector payload module_.imports add_import));
  if module_.functions <> [] then
    emit (section 3 (fun payload -> add_vector payload module_.functions (fun buffer function_ -> add_type_index buffer function_.function_type)));
  if module_.tables <> [] then
    emit (section 4 (fun payload -> add_vector payload module_.tables (fun buffer table -> add_table_type buffer table.table_type)));
  if module_.tags <> [] then
    emit (section 13 (fun payload -> add_vector payload module_.tags (fun buffer tag -> add_byte buffer 0x00; add_type_index buffer tag.tag_type)));
  if module_.globals <> [] then
    emit (section 6 (fun payload ->
        add_vector payload module_.globals (fun buffer global ->
            add_global_type buffer global.global_type;
            add_const_expr buffer global.global_init)));
  if module_.exports <> [] then emit (section 7 (fun payload -> add_vector payload module_.exports add_export));
  let declared = referenced_functions module_ in
  if declared <> [] then
    emit (section 9 (fun payload ->
        add_byte payload 0x01;
        add_byte payload 0x03;
        add_byte payload 0x00;
        add_vector payload declared add_func_index));
  if module_.functions <> [] then (
    List.iter
      (fun function_ ->
        let body = Buffer.create 128 in
        add_body body function_;
        if Buffer.length body > limits.Validate.max_body_bytes then failf "function body exceeds the configured byte bound")
      module_.functions;
    emit (section 10 (fun payload -> add_vector payload module_.functions add_body)));
  let name_payload = Buffer.create 256 in
  add_name name_payload "name";
  add_standard_names module_ imported_func_count imported_table_count imported_global_count imported_tag_count name_payload;
  if Buffer.length name_payload > String.length "name" + 1 then add_section buffer 0 name_payload;
  let encoded = Buffer.contents buffer in
  if String.length encoded > limits.Validate.max_module_bytes then failf "module exceeds the configured byte bound";
  encoded

let serialize ?(limits = Validate.default_limits) module_ =
  try
    Validate.validate_exn ~limits module_;
    Ok (encode_validated ~limits module_)
  with Validate.Invalid message -> Error message

let serialize_exn ?(limits = Validate.default_limits) module_ =
  Validate.validate_exn ~limits module_;
  encode_validated ~limits module_

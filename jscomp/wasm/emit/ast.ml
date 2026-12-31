(* A deliberately bounded, target-neutral core WebAssembly AST.  Indices are
   distinct so a lowering cannot accidentally use a function as a tag. *)

type type_index = Type_index of int
type func_index = Func_index of int
type global_index = Global_index of int
type table_index = Table_index of int
type tag_index = Tag_index of int

type heap_type =
  | Type of type_index
  | Any
  | Eq
  | I31
  | Struct
  | Array
  | Func
  | Exn
  | None_heap
  | No_func
  | No_exn

type ref_type = { nullable : bool; heap : heap_type }
type value_type = I32 | I64 | F64 | Ref of ref_type
type packed_type = I8 | I16
type storage_type = Value of value_type | Packed of packed_type

type func_type = { params : value_type list; results : value_type list }

type field_type = {
  field_label : string option;
  storage : storage_type;
  mutable_ : bool;
}

type composite_type =
  | Composite_func of func_type
  | Composite_struct of field_type list
  | Composite_array of field_type

type subtype = {
  type_label : string option;
  final : bool;
  supertypes : type_index list;
  composite : composite_type;
}

(* A [Rec_type] is always explicit in the AST.  The encoder uses the shortest
   standards-compliant encoding for a nominal final singleton. *)
type type_group = Rec_type of subtype list

type block_type =
  | Block_empty
  | Block_value of value_type
  | Block_type of type_index

type i32_unary = I32_eqz | I32_clz | I32_ctz | I32_popcnt
type i64_unary = I64_eqz | I64_clz | I64_ctz | I64_popcnt

type f64_unary =
  | F64_abs
  | F64_neg
  | F64_ceil
  | F64_floor
  | F64_trunc
  | F64_nearest
  | F64_sqrt

type i32_binary =
  | I32_eq | I32_ne
  | I32_lt_s | I32_lt_u | I32_gt_s | I32_gt_u
  | I32_le_s | I32_le_u | I32_ge_s | I32_ge_u
  | I32_add | I32_sub | I32_mul | I32_div_s | I32_div_u
  | I32_rem_s | I32_rem_u | I32_and | I32_or | I32_xor
  | I32_shl | I32_shr_s | I32_shr_u | I32_rotl | I32_rotr

type i64_binary =
  | I64_eq | I64_ne
  | I64_lt_s | I64_lt_u | I64_gt_s | I64_gt_u
  | I64_le_s | I64_le_u | I64_ge_s | I64_ge_u
  | I64_add | I64_sub | I64_mul | I64_div_s | I64_div_u
  | I64_rem_s | I64_rem_u | I64_and | I64_or | I64_xor
  | I64_shl | I64_shr_s | I64_shr_u | I64_rotl | I64_rotr

type f64_binary =
  | F64_eq | F64_ne | F64_lt | F64_gt | F64_le | F64_ge
  | F64_add | F64_sub | F64_mul | F64_div | F64_min | F64_max
  | F64_copysign

type conversion =
  | I32_wrap_i64
  | I64_extend_i32_s
  | I64_extend_i32_u
  | I32_trunc_f64_s
  | I32_trunc_f64_u
  | I64_trunc_f64_s
  | I64_trunc_f64_u
  | F64_convert_i32_s
  | F64_convert_i32_u
  | F64_convert_i64_s
  | F64_convert_i64_u
  | I64_reinterpret_f64
  | F64_reinterpret_i64

type catch = {
  catch_tag : tag_index;
  catch_label : int;
  catch_ref : bool;
}

type instr =
  | Unreachable
  | Nop
  | Drop
  | Select of value_type
  | Debug of string * instr
  | Block of block_type * instr list
  | Loop of block_type * instr list
  | If of block_type * instr list * instr list
  | Br of int
  | Br_if of int
  | Return
  | Call of func_index
  | Call_ref of type_index
  | Return_call of func_index
  | Return_call_ref of type_index
  | Local_get of int
  | Local_set of int
  | Local_tee of int
  | Global_get of global_index
  | Global_set of global_index
  | Ref_func of func_index
  | I32_const of int32
  | I64_const of int64
  | F64_const of int64 (* Raw IEEE-754 bits; NaNs are not canonicalized. *)
  | I32_unary of i32_unary
  | I64_unary of i64_unary
  | F64_unary of f64_unary
  | I32_binary of i32_binary
  | I64_binary of i64_binary
  | F64_binary of f64_binary
  | Convert of conversion
  | Struct_new of type_index
  | Struct_new_default of type_index
  | Struct_get of type_index * int
  | Struct_get_packed of type_index * int * bool (* [true] = signed *)
  | Struct_set of type_index * int
  | Array_new of type_index
  | Array_new_default of type_index
  | Array_get of type_index
  | Array_get_packed of type_index * bool (* [true] = signed *)
  | Array_set of type_index
  | Array_len of type_index
  | Ref_null of heap_type
  | Ref_is_null
  | Ref_eq
  | Ref_as_non_null
  | Ref_test of ref_type
  | Ref_cast of ref_type
  | Ref_i31
  | I31_get of bool (* [true] = signed *)
  | Throw of tag_index
  | Throw_ref
  (* Final EH: this is [try_table], never legacy [try]/[catch]/[delegate]. *)
  | Try_table of block_type * catch list * instr list

type const_expr =
  | Const_i32 of int32
  | Const_i64 of int64
  | Const_f64 of int64
  | Const_ref_null of heap_type
  | Const_ref_func of func_index
  | Const_global_get of global_index

type limits = { min : int64; max : int64 option }
type global_type = { global_value : value_type; global_mutable : bool }
type table_type = { table_limits : limits; table_element : ref_type }

type import_desc =
  | Import_func of type_index
  | Import_table of table_type
  | Import_global of global_type
  | Import_tag of type_index

type import = {
  import_module : string;
  import_name : string;
  import_label : string option;
  import_desc : import_desc;
}

type function_ = {
  function_type : type_index;
  function_locals : (string option * value_type) list;
  function_body : instr list;
  function_label : string option;
}

type table = { table_type : table_type; table_label : string option }
type global = { global_type : global_type; global_init : const_expr; global_label : string option }
type tag = { tag_type : type_index; tag_label : string option }

type export_desc =
  | Export_func of func_index
  | Export_table of table_index
  | Export_global of global_index
  | Export_tag of tag_index

type export = { export_name : string; export_desc : export_desc }

type module_ = {
  types : type_group list;
  imports : import list;
  functions : function_ list;
  tables : table list;
  globals : global list;
  tags : tag list;
  exports : export list;
}

let nullable heap = Ref { nullable = true; heap }
let non_null heap = Ref { nullable = false; heap }
let func_type params results = { params; results }
let subtype ?(final = true) ?(supertypes = []) ?label composite =
  { type_label = label; final; supertypes; composite }

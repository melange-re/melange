module Struct_shape = Shape
open Melange_compiler_libs
module Shape = Struct_shape

(** Exact record labels recovered from CRC-checked CMI declarations, keyed by
    both local and fully-qualified [Path.name]. *)
type records = (string * (Types.type_expr list * (string * Types.type_expr) list)) list

val records_of_cmi : Cmi_format.cmi_infos -> records

val validate : records:records -> Types.type_expr -> Shape.value -> string option
(** Conservatively compare a complete, bounded CMW provenance value with the
    actual CMI type.  CMW may erase a physical structural description, but may
    never add, erase or change a retained callable arrow.  Result evidence
    advances by the actual physical source activation; administrative leading
    zero-stage activations keep their residual without consuming an arrow.
    Known record identities and each recursively callable field must agree.
    Unresolved CMI shapes can retain non-callable containers only.

    The CMI argument itself comes from a separately path/CRC-checked trusted
    signature.  [records_of_cmi] covers declarations local to that signature;
    lowering may supply an expanded table from its CRC-checked annotation
    closure.  An unresolved external structure cannot manufacture callability. *)

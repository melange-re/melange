module Struct_shape = Shape
open Melange_compiler_libs
module Shape = Struct_shape

(** Concrete record declarations recovered from CRC-checked CMIs.  Each entry
    retains its declaring unit and exact local [Ident.t]; the representation is
    private so callers cannot reintroduce a flat, name-only lookup table. *)
type records

exception Error of string

val records_of_cmi : Cmi_format.cmi_infos -> records
val records_of_cmis : Cmi_format.cmi_infos list -> records

type variants

type variant_declaration = {
  owner : string;
  owner_crc : Digest.t;
  identity : Ident.t;
  uid : Types.Uid.t;
  declaration : Types.type_declaration;
}
(** A CMI-owned variant candidate. Representation eligibility, constant/block
    partitions and component instantiation are checked separately by the typed
    variant contract; this table does not invent a CMW representation. *)

val variants_of_cmi : Cmi_format.cmi_infos -> variants
val variants_of_cmis : Cmi_format.cmi_infos list -> variants

val variant_of_path :
  owner:string -> variants:variants ->
  ?local_annotations:(string * (Ident.t * Types.Uid.t) list) ->
  Path.t -> variant_declaration option
(** The same owner-scoped identity/UID resolution used by [shape_of_type]. *)

val constructors_of_uid :
  variants -> Types.Uid.t ->
  (variant_declaration * Types.constructor_declaration) list
(** Resolve only an exact compiler constructor UID. The caller must reject both
    absence and multiple candidates and still validate the declaration. *)

val shape_of_type :
  owner:string -> records:records -> ?local_annotations:(string * (Ident.t * Types.Uid.t) list) ->
  (int * Shape.t) list -> Types.type_expr -> Shape.t
(** Resolve [Types.Tconstr] against the declaration identity of [owner].
    [local_annotations] is only for pre-serialization Typedtree annotations:
    its first component is the sole owning CMI, and the second pairs the
    source-local identifiers with their declaration UIDs. This repairs CMI
    saving renumbering by exact UID, never by a bare name or another CMI.
    Within serialized CMIs, [Ident.same] remains the local lookup rule.
    Descending into an external record switches the owner to that record's
    declaring CMI.  Only the exact qualified [Stdlib.ref] path receives the
    standard library's concrete one-field representation. *)

val validate : owner:string -> records:records -> Types.type_expr -> Shape.value -> string option
(** Conservatively compare a complete, bounded CMW provenance value with the
    actual CMI type.  CMW may erase a physical structural description, but may
    never add, erase or change a retained callable arrow.  Result evidence
    advances by the actual physical source activation; administrative leading
    zero-stage activations keep their residual without consuming an arrow.
    Known record identities and each recursively callable field must agree.
    Unresolved CMI shapes can retain non-callable containers only.

    The CMI arguments come from separately path/CRC-checked trusted signatures.
    [records_of_cmi] covers declarations local to one signature;
    [records_of_cmis] combines its loaded, CRC-checked annotation closure.
    [owner] scopes otherwise-unqualified local type paths to the actual CMI
    being checked; no importer-local bare-name declaration is substituted. *)

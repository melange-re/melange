(** A standalone host semantic model. It is not a Wasm, CMW, JavaScript or
    foreign ABI specification, and does not compile OCaml to WebAssembly. *)
type value
type callable_handle
type opaque_handle
type engine = value list -> (value, string) result

type arg_label = Nolabel | Labelled of string | Optional of string

type typed_shape = {
  schema_version : int;
  source_labels : arg_label list option;
  optional_defaults : int;
  erased_optional_arguments : int;
  erased_local_variables : int;
  stages : int list;
  free_variable_order : string option;
  owner : string;
  calling_mode : string;
}
(** A description obtained by a trusted local Typedtree/Lambda adapter. Source
    labels are observational metadata, not a dynamic dispatch algorithm. The
    constructor of [Callable.of_observation] has the precondition that this
    declaration was actually checked by its caller; this model cannot certify
    an engine or its source declaration. *)

type observation =
  | Unknown_observation
  | Typed_closure of typed_shape

type direct_call = {
  source_schema : int;
  width : int;
}

type guarded_closure = {
  descriptor_schema : int;
  contract_version : int;
  owner : string;
  generated_wasm_identity : string;
}
(** Identity to be resolved by captain-owned provenance and closure-layout
    validation. Supplying equal strings to this model does not validate them. *)

type array_descriptor = {
  descriptor_schema : int;
  contract_version : int;
  length : int;
}
(** A descriptor *observed from a model array*, not trusted based on a raw tag.
    The host prototype fixes descriptor and contract versions to 1. *)

exception Wrong_type of string
exception Out_of_bounds of int
exception Negative_index of int
exception Unresolved_guard
exception Unknown_callability
exception Unsupported_schema of { expected : int; actual : int }
exception Stage_error of string
exception Mismatch of string

val schema_version : int
val int : int -> value
val bool : bool -> value
val string : string -> value
val block : tag:int -> value list -> value
val mutable_block : tag:int -> value list -> value
val array : ?contract_version:int -> value list -> value
val cell : value -> value
val opaque : name:string -> opaque_handle

val field : value -> tag:int -> index:int -> value
val set_field : value -> tag:int -> index:int -> value -> unit
val index : value -> int -> value
val set_index : value -> int -> value -> unit
val describe_array : expected_version:int -> value -> array_descriptor
val checked_index : expected_version:int -> descriptor:array_descriptor ->
                    value -> int -> value
(** Compare the consumer's full expected descriptor with the actual array, then
    check the index against its *actual length*. Unknown/old versions refuse. *)
val read_cell : value -> value
val write_cell : value -> value -> unit
val length : value -> int
val as_int : value -> int
val as_bool : value -> bool
val as_callable : value -> callable_handle

module Callable : sig
  type t = callable_handle
  val to_value : t -> value
  val of_observation : observation -> engine -> t
  (** [Typed_closure] must already have been established as a local descriptor.
      Unknown data cannot become callable. *)

  val describe : t -> typed_shape
  val of_direct_total_arrow : direct_call -> engine -> t
  (** An authority seam for an *already-vetted local* positive total arrow.
      This does not perform source typing or grant foreign callability. *)

  val of_guarded_ml_closure : observation -> guarded_closure -> engine -> t
  (** A separate captain-owned authority seam. It requires a local typed stage
      declaration and explicit owner/version/generated-Wasm-guard identity.
      It never accepts raw block tags, CMI CRC/UID alone, or Unknown data. *)

  val stages : t -> int list
  val call : t -> value list -> (value, string) result
  (** Positional execution after the captain's typed adapter has resolved any
      labels/default erasure. A zero stage calls its engine with no arguments;
      an empty stage vector gives a zero-argument terminal activation. Further
      arguments can only be consumed by a checked callable result. *)
end

val validate_transfer : int -> value list -> value list
(** Arithmetic width check at a host-model transfer boundary. This does not
    prove OR/shared arms exit with identical Lambda binder sets. *)

val guarded_arrow : observation -> (unit, string) result
(** Validate the descriptor without granting an import/export identity. *)

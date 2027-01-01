open Melange_compiler_libs

(** Provenance is never replaced with a plausible-looking fallback. Successful
    compiler capture uses [Known]; adapters can retain an explicit unavailable
    or failed state when that evidence is not present. *)
type 'a evidence =
  | Known of 'a
  | Unknown of { reason : string }
  | Error of { message : string }

type pattern_annotation = {
  identity : Ident.t;
  uid : Types.Uid.t;
  constructor : Types.Uid.t;
  component : int;
  typ : Types.type_expr;
  value_kind : Lambda.value_kind;
}

type t = {
  source_filename : string evidence;
  output_prefix : string evidence;
  module_name : string evidence;
  export_identifiers : Ident.t list;
  local_types : (Ident.t * Types.type_expr) list;
  local_declaration_uids : (Ident.t * Types.Uid.t) list;
  (* Source-local declaration paths paired with their stable UIDs from the
     final Typedtree environment. Only current-unit annotations use these;
     serialized CMI paths continue to use exact declaration identities. *)
  typedtree : Typedtree.structure option;
  local_pattern_annotations : pattern_annotation list;
  (* Exact Typedtree binder identity and UID paired with its constructor UID,
     tuple-component index, and the binder's source type. These annotations do
     not assign any simplified-Lambda branch by source order or location. *)
  program : Lambda.program;
}

val local_pattern_annotations : Typedtree.structure -> pattern_annotation list
(** Collect exact Typedtree component binders without assigning them to
    simplified Lambda branches. This read-only view is also useful to CMT-based
    contract probes. *)

val snapshot :
  source_filename:string ->
  output_prefix:string ->
  module_name:string ->
  export_identifiers:Ident.t list ->
  typedtree:Typedtree.structure ->
  Lambda.program ->
  t

val configure : string option -> unit
(** [configure (Some directory)] selects an existing directory for experimental
    textual diagnostics. [configure None] disables capture. The initial setting
    is disabled. This is not a Wasm target or a serialized Lambda interface. *)

val enabled : unit -> bool
(** Whether textual capture was explicitly enabled. *)

val capture : t -> unit
(** When enabled, preserve the whole simplified program and its provenance in a
    textual diagnostic named [<module>.lambda-capture] in the configured
    directory. Do nothing when disabled. *)

val pp : Format.formatter -> t -> unit

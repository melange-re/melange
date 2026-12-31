type pair = Unit_info.t * Artifact_manifest.artifact_unit

type assurance =
  | Synthetic_metadata_only
  | Bounded_cmi of Cmi_check.t list

type t
val prepare : pair list -> roots:string list -> t
val initialization_order : t -> string list
val instantiation_order : t -> string list
val render : t -> assurance -> string * string
(** Produce deterministic [link-manifest.json] and [run.mjs] contents. *)

val write : string -> string -> string -> unit

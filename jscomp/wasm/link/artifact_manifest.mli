type artifact_unit = {
  cmw_path : string;
  cmw_sha256 : string;
  wasm_sha256 : string;
  cmi_sha256 : string;
}

type t = { units : artifact_unit list; roots : string list }
type error = { source : string; line : int; message : string }
exception Error of error

val current_header : string
val of_string : source:string -> string -> t
val read_file : string -> t
val resolve_unit_paths : manifest_path:string -> t -> (Unit_info.t * artifact_unit) list
(** Decode all CMW records. Sha-256 verification belongs to preflight/composition,
    never to this parser alone. *)

val wasm_path : artifact_unit -> string
val pp_error : Format.formatter -> error -> unit
val error_to_string : error -> string

open Melange_compiler_libs

(** Provenance is never replaced with a plausible-looking fallback. Successful
    compiler capture uses [Known]; adapters can retain an explicit unavailable
    or failed state when that evidence is not present. *)
type 'a evidence =
  | Known of 'a
  | Unknown of { reason : string }
  | Error of { message : string }

type t = {
  source_filename : string evidence;
  output_prefix : string evidence;
  module_name : string evidence;
  export_identifiers : Ident.t list;
  program : Lambda.program;
}

val snapshot :
  source_filename:string ->
  output_prefix:string ->
  module_name:string ->
  export_identifiers:Ident.t list ->
  Lambda.program ->
  t

val configure : string option -> unit
(** [configure (Some directory)] selects an existing directory for experimental
    textual diagnostics. [configure None] disables capture. The initial setting
    is disabled. This is not a Wasm target or a serialized Lambda interface. *)

val enabled : unit -> bool
(** Whether textual capture was explicitly enabled. *)

val capture :
  source_filename:string ->
  output_prefix:string ->
  module_name:string ->
  export_identifiers:Ident.t list ->
  Lambda.program ->
  unit
(** When enabled, preserve the whole simplified program and its provenance in a
    textual diagnostic named [<module>.lambda-capture] in the configured
    directory. Do nothing when disabled. *)

val pp : Format.formatter -> t -> unit

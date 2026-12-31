open Melange_compiler_libs

exception Error of string

val render : Cmi_format.cmi_infos -> Types.type_expr -> string
(** Canonical, delimited CMI type identity. Paths use their declaring CMI CRC;
    this is not an expansion of aliases or record declarations. *)

(* Failure is on a non-function export, never silently an empty signature. *)
val canonical : Cmi_format.cmi_infos -> Types.type_expr -> string
val module_alias : Cmi_format.cmi_infos -> Path.t -> string
(** Alias for [render], for the linker's shared CMI checker. *)

val language : Cmi_format.cmi_infos -> Types.type_expr -> string list * string
(** Canonical leading unlabelled arrows and their exact remaining result. *)

type error = { message : string }
exception Error of error

val tag_namespace : string -> string
val native_exception : Unit_info.t -> Unit_info.tag_signature
val exception_tag_dependency : Unit_info.t -> string option

val validate : Unit_info.t list -> Graph.plan
(** Check source-unit/typed-provider relationships independently of an optional
    CMI verifier. This is a bounded metadata check, never a source acceptance
    certificate. *)

val validate_with_dependencies : Unit_info.t list -> string list -> Graph.plan

val error_to_string : error -> string
val pp_error : Format.formatter -> error -> unit

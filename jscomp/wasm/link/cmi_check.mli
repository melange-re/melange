(** Actual CMI type exactness and recursive structured-value evidence. *)
type language_type = {
  representation : string;
  parameters : string list;
  result : string option;
  structure : structured_type option;
}
and structured_type =
  | List of language_type
  | Tuple of language_type list
  | Record of record_type
and record_type = {
  path : string;
  constructor_name : string;
  fields : record_field list;
}
and record_field = {
  label : string;
  ordinal : int;
  mutable_ : bool;
  field_type : language_type;
}

type value = {
  source_name : string;
  language_type : string;
  (** The [parameters]/[result] in [language_shape] cover the full observed
      arrow chain. [arity] and [language_result] instead describe the
      compiler-declared source-call stage and its exact residual arrow. *)
  language_shape : language_type;
  arity : int option;
  language_result : string option;
}

type t = {
  module_name : string;
  values : value list;
  local_cmi_checked : bool;
  transitive_type_closure_checked : bool;
  type_closure_unknown : string;
}

type error = { source : string; message : string }
exception Error of error

val verify : Unit_info.t -> t
val find_value : t -> string -> value option
val pp_error : Format.formatter -> error -> unit
val error_to_string : error -> string

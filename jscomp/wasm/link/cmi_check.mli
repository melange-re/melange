type value = {
  source_name : string;
  language_type : string;
  arity : int option;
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

type plan = {
  instantiation_order : Unit_info.t list;
  initialization_order : Unit_info.t list;
  requested_roots : string list;
}

type error =
  | Duplicate_unit of string
  | Duplicate_root of string
  | Unknown_root of string
  | Missing_provider of { consumer : string; provider : string; reason : string }
  | Root_cycle of string list
  | Provider_cycle of string list

exception Error of error

val plan : Unit_info.t list -> roots:string list -> plan
val pp_error : Format.formatter -> error -> unit
val error_to_string : error -> string

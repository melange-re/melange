type evidence = Known of string | Unknown of string

type required_kind = Module_root | Exception_symbol

type required_global = {
  module_name : string;
  export_name : string;
  kind : required_kind;
}

type cmi_crc = { unit_name : string; digest : string option }

type type_identity = { scope : string; identity : string; representation : string }

type tag_signature = { owner : string; export_name : string; payload : string list }

type signature = {
  owner : string;
  export_name : string;
  parameters : string list;
  results : string list;
  convention : string;
  language_parameters : string list;
  language_result : string;
}

type export = {
  source_name : string;
  ordinal : int;
  value_kind : [ `Eqref | `Closure ];
}

type export_shape = {
  source_name : string;
  shape : Shape.t;
  stages : int list option;
  nested : Shape.nesting option;
}

type registration = {
  import_module : string;
  import_name : string;
  export_name : string;
  function_name : string;
  arity : int;
}

type t = {
  format : string;
  version : int;
  report_abi : string;
  compiler_syntax : string;
  compiler_revision : evidence;
  module_name : string;
  cmi_digest : evidence;
  cmi_path : evidence;
  cmi_sign : evidence;
  cmi_all_cmi_crcs : cmi_crc list;
  source_filename : evidence;
  output_prefix : evidence;
  main_module_block_size : int;
  required_globals : required_global list;
  exports : export list;
  export_shapes : export_shape list;
  type_identities : type_identity list;
  signatures : signature list;
  tags : tag_signature list;
  canonical_root : string;
  root_layout : string;
  registration_table : registration list;
  initialization_export : string;
  main_export : string;
  root_global_export : string;
  integer_representation : string;
  unknowns : string list;
}

type limits = {
  max_bytes : int;
  max_string_bytes : int;
  max_path_bytes : int;
  max_identifier_bytes : int;
  max_items : int;
  max_unknowns : int;
}

type error = { source : string; offset : int; message : string }

exception Error of error

val default_limits : limits
val current_format : string
val current_version : int
val of_string : ?limits:limits -> source:string -> string -> t
val read : ?limits:limits -> source:string -> in_channel -> t
val read_file : ?limits:limits -> string -> t
val encode : t -> string
(** Deterministic little-endian CMW v4 encoding with explicit lengths and no
    native OCaml marshalling. *)

val pp_error : Format.formatter -> error -> unit
val error_to_string : error -> string

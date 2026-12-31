type evidence = Known of string | Unknown of string
type required_kind = Module_root | Exception_symbol
type required_global = { module_name : string; export_name : string; kind : required_kind }
type cmi_crc = { unit_name : string; digest : string option }
type type_identity = { scope : string; identity : string; representation : string }
type tag_signature = { owner : string; export_name : string; payload : string list }
type signature = { owner : string; export_name : string; parameters : string list; results : string list; convention : string;
  language_parameters : string list; language_result : string }
type export = { source_name : string; ordinal : int; value_kind : [ `Eqref | `Closure ] }
type registration = { import_module : string; import_name : string; export_name : string; function_name : string; arity : int }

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

let current_format = "melange-private-cmw"
let current_version = 2

let encode info =
  let buffer = Buffer.create 256 in
  let byte value = Buffer.add_char buffer (Char.chr value) in
  let u32 value =
    if value < 0 then invalid_arg "negative CMW length";
    List.iter (fun shift -> Buffer.add_char buffer (Char.chr ((value lsr shift) land 0xff))) [ 0; 8; 16; 24 ]
  in
  let string value = u32 (String.length value); Buffer.add_string buffer value in
  let list encode_item values = u32 (List.length values); List.iter encode_item values in
  let evidence_item = function Known value -> byte 1; string value | Unknown reason -> byte 0; string reason in
  Buffer.add_string buffer "MCMW";
  u32 info.version;
  string info.format;
  string info.report_abi;
  string info.compiler_syntax;
  evidence_item info.compiler_revision;
  string info.module_name;
  evidence_item info.cmi_digest;
  evidence_item info.cmi_path;
  evidence_item info.cmi_sign;
  list
    (fun (item : cmi_crc) ->
      string item.unit_name;
      match item.digest with None -> byte 0 | Some value -> byte 1; string value)
    info.cmi_all_cmi_crcs;
  evidence_item info.source_filename;
  evidence_item info.output_prefix;
  u32 info.main_module_block_size;
  list
    (fun (item : required_global) ->
      string item.module_name;
      string item.export_name;
      byte (match item.kind with Module_root -> 0 | Exception_symbol -> 1))
    info.required_globals;
  list
    (fun (item : export) ->
      string item.source_name;
      u32 item.ordinal;
      byte (match item.value_kind with `Eqref -> 0 | `Closure -> 1))
    info.exports;
  list
    (fun (item : type_identity) -> string item.scope; string item.identity; string item.representation)
    info.type_identities;
  list
    (fun (item : signature) ->
      string item.owner;
      string item.export_name;
      list string item.parameters;
      list string item.results;
      string item.convention;
      list string item.language_parameters;
      string item.language_result)
    info.signatures;
  list
    (fun (item : tag_signature) -> string item.owner; string item.export_name; list string item.payload)
    info.tags;
  string info.canonical_root;
  string info.root_layout;
  list
    (fun (item : registration) ->
      string item.import_module;
      string item.import_name;
      string item.export_name;
      string item.function_name;
      u32 item.arity)
    info.registration_table;
  string info.initialization_export;
  string info.main_export;
  string info.root_global_export;
  string info.integer_representation;
  list string info.unknowns;
  Buffer.contents buffer

module Cmi_format = Melange_compiler_libs.Cmi_format
module Config = Melange_compiler_libs.Config
module Predef = Melange_compiler_libs.Predef
module Printtyp = Melange_compiler_libs.Printtyp
module Types = Melange_compiler_libs.Types

module String_map = Map.Make (String)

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

let pp_error ppf { source; message } = Format.fprintf ppf "%s: %s" source message
let error_to_string error = Format.asprintf "%a" pp_error error

type cmi_entry =
  | Cmi_value of Types.type_expr
  | Cmi_alias of Path.t
  | Cmi_exception of Ident.t * Types.extension_constructor
  | Cmi_module

let verify (info : Unit_info.t) =
  let source = match info.Unit_info.cmi_path with Known path -> path | Unknown reason ->
    raise (Error { source = info.module_name; message = "CMI provenance unavailable: " ^ reason })
  in
  let fail message = raise (Error { source; message }) in
  if info.report_abi <> "CMW.report-abi.v1" then fail ("unsupported report ABI " ^ info.report_abi);
  if Git_commit.version = "" then fail "running linker has no compiler source-revision provenance";
  if info.compiler_syntax <> Config.version then
    fail (Printf.sprintf "compiler syntax mismatch: CMW has %S, current compiler has %S" info.compiler_syntax Config.version);
  (match info.compiler_revision with
   | Known revision when revision = Git_commit.version -> ()
   | Known revision -> fail (Printf.sprintf "incompatible compiler revisions: CMW declares %S, running linker declares %S" revision Git_commit.version)
   | Unknown reason -> fail ("compiler revision unavailable: " ^ reason));
  let channel = open_in_bin source in
  (try
     let length = in_channel_length channel in
     close_in channel;
     if length < 0 || length > 16 * 1024 * 1024 then fail "CMI exceeds the trusted 16 MiB bound"
   with exn -> close_in_noerr channel; raise exn);
  let cmi =
    try Cmi_format.read_cmi source with
    | Cmi_format.Error error -> fail (Format.asprintf "trusted CMI read failed: %a" Cmi_format.report_error error)
    | Sys_error message -> fail ("trusted CMI read failed: " ^ message)
    | exn -> fail ("trusted CMI decode failed: " ^ Printexc.to_string exn)
  in
  if cmi.cmi_name <> info.module_name then
    fail (Printf.sprintf "CMI module mismatch: metadata %s, actual %s" info.module_name cmi.cmi_name);
  let actual_crcs = List.map (fun (name, digest) -> { Unit_info.unit_name = name; digest = Option.map Digest.to_hex digest }) cmi.cmi_crcs in
  if actual_crcs <> info.cmi_all_cmi_crcs then fail "CMW cmi_all_cmi_crcs differs from the trusted CMI";
  let own_digest = match cmi.cmi_crcs with
    | (name, Some digest) :: _ when name = cmi.cmi_name -> Digest.to_hex digest
    | _ -> fail "trusted CMI lacks its own BLAKE128 identity"
  in
  (match info.cmi_digest with
   | Known digest when digest = own_digest -> ()
   | Known _ -> fail "CMW own CMI digest differs from the trusted CMI"
   | Unknown reason -> fail ("own CMI digest unavailable: " ^ reason));
  let rendered = Format.asprintf "%a" Printtyp.signature cmi.cmi_sign in
  (match info.cmi_sign with
   | Known signature when signature = rendered -> ()
   | Known _ -> fail "CMW cmi_sign differs from the trusted CMI signature"
   | Unknown reason -> fail ("CMI signature unavailable: " ^ reason));
  let own_types = List.fold_left (fun set item ->
    match item with Types.Sig_type (id, _, _, _) -> Ident.Set.add id set | _ -> set)
    Ident.Set.empty cmi.cmi_sign
  in
  let crc_table = List.fold_left (fun table (name, digest) ->
    String_map.add name (Option.map Digest.to_hex digest) table)
    String_map.empty cmi.cmi_crcs
  in
  let path_identity path =
    match Predef.find_type_constr path with
    | Some kind ->
        let name = match kind with
          | `Int -> "int" | `Char -> "char" | `String -> "string" | `Bytes -> "bytes"
          | `Float -> "float" | `Continuation -> "continuation" | `Array -> "array"
          | `Nativeint -> "nativeint" | `Int32 -> "int32" | `Int64 -> "int64"
          | `Lazy_t -> "lazy_t" | `Extension_constructor -> "extension_constructor"
          | `Floatarray -> "floatarray" | `Iarray -> "iarray" | `Atomic_loc -> "atomic_loc"
          | `Todo_info -> "todo_info" | `Bool -> "bool" | `Unit -> "unit" | `Exn -> "exn"
          | `Eff -> "eff" | `List -> "list" | `Option -> "option"
        in
        "predef:" ^ name
    | None ->
        let root, local = match path with
          | Path.Pident id when Ident.Set.mem id own_types -> info.module_name, true
          | Path.Pident id -> Ident.name id, false
          | Path.Pdot _ -> Ident.name (Path.head path), false
          | Path.Papply _ -> fail ("functor-application type path is unsupported: " ^ Path.name path)
          | Path.Pextra_ty _ -> fail ("extra constructor/type path is unsupported: " ^ Path.name path)
        in
        let suffix = Path.name path in
        let scoped = if local && not (String.starts_with ~prefix:(info.module_name ^ ".") suffix) then info.module_name ^ "." ^ suffix else suffix in
        (match String_map.find_opt root crc_table with
         | Some (Some digest) -> "cmi:" ^ scoped ^ "@" ^ digest (* Canonical ASCII BLAKE128, not raw digest bytes. *)
         | Some None -> fail ("type path has no BLAKE128 identity: " ^ scoped)
         | None -> fail ("type path lacks an actual CMI CRC relationship: " ^ scoped))
  in
  let nodes = ref 0 in
  let add_bounded output text =
    if Buffer.length output + String.length text > 65_536 then fail "language type identity exceeds 64 KiB";
    Buffer.add_string output text
  in
  let rec encode_type output depth expression =
    incr nodes;
    if !nodes > 16_384 then fail "language type node count exceeds 16384";
    if depth > 128 then fail "language type nesting exceeds 128";
    match Types.get_desc expression with
    | Types.Tconstr (path, arguments, _) ->
        add_bounded output "apply(";
        List.iteri (fun index argument ->
          if index > 0 then add_bounded output ",";
          encode_type output (depth + 1) argument) arguments;
        add_bounded output (path_identity path);
        add_bounded output ")"
    | Types.Tarrow (Asttypes.Nolabel, parameter, result, _) ->
        add_bounded output "arrow(";
        encode_type output (depth + 1) parameter;
        add_bounded output ",";
        encode_type output (depth + 1) result;
        add_bounded output ")"
    | Types.Tarrow _ -> fail "labelled/optional arrows are outside the typed Wasm call subset"
    | Types.Ttuple elements ->
        add_bounded output "tuple(";
        List.iteri (fun index (label, expression) ->
          (match label with None -> () | Some _ -> fail "labelled tuple elements are outside the typed subset");
          if index > 0 then add_bounded output ",";
          encode_type output (depth + 1) expression) elements;
        add_bounded output ")"
    | Types.Texpand (expanded, abbreviation) ->
        add_bounded output "expand(";
        add_bounded output (path_identity abbreviation.abbr_path);
        List.iter (fun argument ->
          add_bounded output ":";
          encode_type output (depth + 1) argument) abbreviation.abbr_args;
        add_bounded output ",";
        encode_type output (depth + 1) expanded;
        add_bounded output ")"
    | Types.Tvar _ -> fail "polymorphic type variables must be explicitly instantiated before Wasm linking"
    | Types.Tpoly (expression, []) ->
        add_bounded output "poly0(";
        encode_type output (depth + 1) expression;
        add_bounded output ")"
    | Types.Tpoly _ -> fail "polymorphic Tpoly relationships require explicit instantiation"
    | Types.Tunivar _ -> fail "universal type variables must be explicitly instantiated before Wasm linking"
    | Types.Tobject _ | Types.Tfield _ | Types.Tnil | Types.Tvariant _
    | Types.Tpackage _ | Types.Tfunctor _ | Types.Tlink _ | Types.Tsubst _ ->
        fail "unsupported Types.type_expr relationship; refusing untyped admission"
  in
  let canonical_type export_name expression =
    try
      nodes := 0;
      let output = Buffer.create 128 in
      encode_type output 0 expression;
      Buffer.contents output
    with Error ({ message; _ } : error) -> fail (export_name ^ ": " ^ message)
  in
  let cmi_entries = List.fold_left (fun table item ->
    match item with
    | Types.Sig_value (id, description, _) -> String_map.add (Ident.name id) (Cmi_value description.Types.val_type) table
    | Types.Sig_module (id, Types.Mp_present, { Types.md_type = Types.Mty_alias path; _ }, _, _) ->
        String_map.add (Ident.name id) (Cmi_alias path) table
    | Types.Sig_module (id, _, _, _, _) -> String_map.add (Ident.name id) Cmi_module table
    | Types.Sig_typext (id, extension, _, _) ->
        String_map.add (Ident.name id) (Cmi_exception (id, extension)) table
    | _ -> table) String_map.empty cmi.cmi_sign
  in
  let values = List.map (fun (export : Unit_info.export) ->
    let entry = match String_map.find_opt export.source_name cmi_entries with
      | Some entry -> entry
      | None -> fail ("CMW export has no actual CMI value/module/exception: " ^ export.source_name)
    in
    let language_type, arity = match entry with
      | Cmi_value expression ->
          let language_type = canonical_type export.source_name expression in
          let rec arity count expression = match Types.get_desc expression with
            | Types.Tarrow (Asttypes.Nolabel, _, result, _) -> arity (count + 1) result
            | Types.Tarrow _ -> fail "labelled/optional function export is outside the typed call subset"
            | _ -> count
          in
          let arity = match arity 0 expression with 0 -> None | count -> Some count in
          language_type, arity
      | Cmi_alias path -> "module-alias(" ^ path_identity path ^ ")", None
      | Cmi_exception (id, extension) ->
          if extension.ext_ret_type <> None then fail "GADT exception result types are outside the bounded source slice";
          let arguments = match extension.ext_args with
            | Types.Cstr_tuple expressions -> List.map (canonical_type export.source_name) expressions
            | Types.Cstr_record _ -> fail "record exception payloads require an explicit record ABI"
          in
          Printf.sprintf "exception:cmi:%s.%s@%s(%s)" info.module_name (Ident.name id) own_digest
            (String.concat "," arguments), None
      | Cmi_module ->
          Printf.sprintf "module-structure:cmi:%s.%s@%s;alias-relationship=unknown"
            info.module_name export.source_name own_digest, None
    in
    let signature = List.find_opt (fun (candidate : Unit_info.signature) ->
      candidate.owner = info.module_name && candidate.export_name = export.source_name) info.signatures
    in
    (match arity, signature with
     | None, None -> ()
     | None, Some _ -> fail ("CMW invents a function signature for non-function CMI value " ^ export.source_name)
     | Some _, None -> fail ("CMW function export lacks a typed signature: " ^ export.source_name)
     | Some expected, Some signature ->
         if signature.parameters <> List.init expected (fun _ -> "eqref") then
           fail ("CMI/CMW closure parameter relation differs for " ^ export.source_name);
         if signature.results <> [ "eqref" ] then
           fail ("CMI/CMW closure result relation differs for " ^ export.source_name);
         if List.length signature.parameters <> expected then
           fail ("cross-unit closure arity differs for " ^ export.source_name));
    let expected_identity = Printf.sprintf "%s/%d" export.source_name export.ordinal in
    if not (List.exists (fun (identity : Unit_info.type_identity) ->
      identity.scope = info.module_name && identity.identity = expected_identity && identity.representation <> "")
      info.type_identities)
    then fail ("CMW export lacks its ordered type identity: " ^ expected_identity);
    { source_name = export.source_name; language_type; arity })
    info.exports
  in
  List.iter (fun (signature : Unit_info.signature) ->
    if signature.owner <> info.module_name then fail "CMW signature owner differs from the source unit";
    if not (List.exists (fun (export : Unit_info.export) -> export.source_name = signature.export_name) info.exports)
    then fail ("CMW signature names a missing export: " ^ signature.export_name)) info.signatures;
  if List.exists (fun (name, entry) ->
    (match entry with Cmi_value _ | Cmi_exception _ -> true | Cmi_alias _ | Cmi_module -> false)
    && not (List.exists (fun (export : Unit_info.export) -> export.source_name = name) info.exports))
    (String_map.bindings cmi_entries)
  then fail "CMI exports a value/exception omitted from the CMW whole-block export table";
  { module_name = info.module_name; values;
    local_cmi_checked = true;
    transitive_type_closure_checked = false;
    type_closure_unknown = "bounded direct CMI walk: external transitive signatures were not decoded" }

let find_value checked name = List.find_opt (fun value -> value.source_name = name) checked.values

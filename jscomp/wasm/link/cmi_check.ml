module Cmi_format = Melange_compiler_libs.Cmi_format
module Config = Melange_compiler_libs.Config
module Predef = Melange_compiler_libs.Predef
module Printtyp = Melange_compiler_libs.Printtyp
module Types = Melange_compiler_libs.Types
module Env = Melange_compiler_libs.Env
module Ctype = Melange_compiler_libs.Ctype
module Cmi_type = Melange_wasm_lowering.Cmi_type
module Shape = Wasm_shape.Shape

(** Canonical CMI types, full leading-arrow observation and the checked
    source-stage prefix/residual relation. None of these observations proves
    a call from a runtime block, tag or field count. *)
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

let pp_error ppf { source; message } = Format.fprintf ppf "%s: %s" source message
let error_to_string error = Format.asprintf "%a" pp_error error

let call_convention =
  "CMW.call.ml-closure.v2:16-eqref-arguments,closure-block,exact-runtime-arity"

(* A declaring CMI may be an annotation-only dependency rather than a runtime
   import.  Extend the locally checked signature with only those dependency
   CMIs whose own identities match the CRCs recorded by their requester.
   Missing or inconsistent dependencies stay unresolved; the shared validator
   then cannot use them to manufacture callable provenance.  The source unit's
   directory precedes the standard search path, and the walk is both
   cycle-safe and bounded. *)
let cmi_declaration_closure source cmi =
  let directories =
    let primary = Filename.dirname source in
    let standard =
      match Sys.getenv_opt "MELANGELIB" with
      | None | Some "" -> []
      | Some paths -> String.split_on_char ':' paths
    in
    primary :: List.filter (fun directory -> not (String.equal directory primary)) standard
  in
  let read_dependency path =
    try
      let channel = open_in_bin path in
      let bounded =
        try
          let length = in_channel_length channel in
          close_in channel;
          length >= 0 && length <= 16 * 1024 * 1024
        with exn -> close_in_noerr channel; raise exn
      in
      if not bounded then None
      else Some (Cmi_format.read_cmi path)
    with
    | Cmi_format.Error _ | Sys_error _ | End_of_file | Failure _
    | Invalid_argument _ -> None
  in
  let own_digest name candidate =
    match List.assoc_opt name candidate.Cmi_format.cmi_crcs with
    | Some (Some digest) -> Some digest
    | Some None | None -> None
  in
  let visited = Hashtbl.create 17 in
  let rec dependency name expected =
    let filename = String.uncapitalize_ascii name ^ ".cmi" in
    List.find_map
      (fun directory ->
        match read_dependency (Filename.concat directory filename) with
        | None -> None
        | Some candidate
          when String.equal candidate.Cmi_format.cmi_name name
               && own_digest name candidate = expected -> Some candidate
        | Some _ -> None)
      directories
    |> fun found ->
        match found with
        | Some candidate -> collect candidate
        | None -> []
  and collect candidate =
    let name = candidate.Cmi_format.cmi_name in
    if Hashtbl.mem visited name || Hashtbl.length visited >= 256 then []
    else begin
      Hashtbl.add visited name ();
      candidate
      :: List.concat_map
           (fun (dependency_name, expected) ->
             if Hashtbl.mem visited dependency_name then []
             else dependency dependency_name expected)
           candidate.Cmi_format.cmi_crcs
    end
  in
  let cmis = collect cmi in
  Wasm_shape.Cmi_provenance.records_of_cmis cmis

let verify (info : Unit_info.t) =
  let source = match info.Unit_info.cmi_path with
    | Known path -> path
    | Unknown reason -> raise (Error {
        source = info.module_name; message = "CMI provenance unavailable: " ^ reason })
  in
  let fail message = raise (Error { source; message }) in
  if info.report_abi <> "CMW.report-abi.v1" then
    fail ("unsupported report ABI " ^ info.report_abi);
  if Git_commit.version = "" then
    fail "running linker has no compiler source-revision provenance";
  if info.compiler_syntax <> Config.version then
    fail (Printf.sprintf
      "compiler syntax mismatch: CMW has %S, current compiler has %S"
      info.compiler_syntax Config.version);
  (match info.compiler_revision with
   | Known revision when revision = Git_commit.version -> ()
   | Known revision -> fail (Printf.sprintf
       "incompatible compiler revisions: CMW declares %S, running linker declares %S"
       revision Git_commit.version)
   | Unknown reason -> fail ("compiler revision unavailable: " ^ reason));
  if info.unknowns <> [] then
    fail "CMW has unresolved compiler diagnostics; refusing uncertain CMI admission";
  let channel = open_in_bin source in
  (try
     let length = in_channel_length channel in
     close_in channel;
     if length < 0 || length > 16 * 1024 * 1024 then
       fail "CMI exceeds the trusted 16 MiB bound"
   with exn -> close_in_noerr channel; raise exn);
  let cmi = try Cmi_format.read_cmi source with
    | Cmi_format.Error error ->
        fail (Format.asprintf "trusted CMI read failed: %a" Cmi_format.report_error error)
    | Sys_error message -> fail ("trusted CMI read failed: " ^ message)
    | exn -> fail ("trusted CMI decode failed: " ^ Printexc.to_string exn)
  in
  if cmi.cmi_name <> info.module_name then
    fail (Printf.sprintf "CMI module mismatch: metadata %s, actual %s"
      info.module_name cmi.cmi_name);
  let actual_crcs = List.map (fun (name, digest) ->
    { Unit_info.unit_name = name; digest = Option.map Digest.to_hex digest }) cmi.cmi_crcs
  in
  if actual_crcs <> info.cmi_all_cmi_crcs then
    fail "CMW cmi_all_cmi_crcs differs from the trusted CMI";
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
  let canonical expression =
    try Cmi_type.canonical cmi expression with
    | Cmi_type.Error message -> fail message
  in
  let records = cmi_declaration_closure source cmi in
  let opaque representation = { representation; parameters = []; result = None; structure = None } in
  let local_types = List.filter_map (fun item -> match item with
    | Types.Sig_type (id, declaration, _, _) -> Some (id, declaration)
    | _ -> None) cmi.cmi_sign
  in
  let local_declaration path =
    match path with
    | Path.Pident id ->
        Option.map snd
          (List.find_opt (fun (candidate, _) -> Ident.same candidate id) local_types)
    | Path.Pdot _ ->
        let text = Path.name path in
        let prefix = info.module_name ^ "." in
        let length = String.length prefix in
        if String.starts_with ~prefix text && String.length text > length then begin
          let name = String.sub text length (String.length text - length) in
          if String.contains name '.' then None
          else match List.filter (fun (id, _) -> Ident.name id = name) local_types with
            | [ (_, declaration) ] -> Some declaration
            | [] | _ :: _ :: _ -> None (* Never guess through shadowed local declarations. *)
        end else None
    | Path.Papply _ | Path.Pextra_ty _ -> None
  in
  let shape_steps = ref 0 in
  let rec language_shape depth expression =
    incr shape_steps;
    if !shape_steps > 16384 then fail "structured CMI type walk exceeds 16384 nodes";
    if depth > 128 then fail "structured CMI type nesting exceeds 128";
    let representation = canonical expression in
    let parameters, result = match Types.get_desc expression with
      | Types.Tarrow (Asttypes.Nolabel, _, _, _) ->
          (try Cmi_type.language cmi expression with
           | Cmi_type.Error message -> fail message)
          |> fun (parameters, result) ->
              if List.length parameters < 1 || List.length parameters > 16 then
                fail "CMI arrow arity exceeds the bounded 1..16 argument slice";
              parameters, Some result
      | Types.Tarrow _ -> fail "labelled/optional arrows are outside the typed call subset"
      | _ -> [], None
    in
    let structure = match Types.get_desc expression with
      | Types.Tarrow _ -> None
      | Types.Ttuple elements -> Some (Tuple (List.map (fun (label, element) ->
          match label with
          | None -> language_shape (depth + 1) element
          | Some _ -> fail "labelled tuple elements are outside the typed subset") elements))
      | Types.Tconstr (path, [element], _) when path = Predef.path_list ->
          Some (List (language_shape (depth + 1) element))
      | Types.Tconstr (path, arguments, _) ->
          (match local_declaration path with
           | None -> None
           | Some declaration ->
               if declaration.Types.type_private = Asttypes.Private then
                 fail "private record declarations are outside the structured-value subset";
               (match declaration.Types.type_kind with
                | Types.Type_record (labels, Types.Record_regular)
                  when declaration.Types.type_manifest = None ->
                    if List.length declaration.Types.type_params <> List.length arguments then
                      fail "record declaration and CMI type arguments differ";
                    let fields = List.mapi (fun ordinal (label : Types.label_declaration) ->
                      let field_expression =
                        if declaration.Types.type_params = [] then label.ld_type
                        else try Ctype.apply Env.empty declaration.Types.type_params
                            label.ld_type arguments with
                          | Ctype.Cannot_apply | Invalid_argument _ ->
                              fail "record declaration type arguments cannot be instantiated"
                      in
                      { label = Ident.name label.ld_id; ordinal;
                        mutable_ = label.ld_mutable = Asttypes.Mutable;
                        field_type = language_shape (depth + 1) field_expression }) labels
                    in
                    Some (Record { path = representation; constructor_name = Path.name path; fields })
                | Types.Type_record _ ->
                    fail "inline, unboxed or manifest records are outside the structured-value subset"
                | Types.Type_abstract _ | Types.Type_open | Types.Type_variant _
                | Types.Type_external _ -> None))
      | Types.Texpand _ -> None (* Never turn an alias/opaque type into a callable value. *)
      | Types.Tvar _ | Types.Tpoly _ | Types.Tunivar _ | Types.Tobject _
      | Types.Tfield _ | Types.Tnil | Types.Tvariant _ | Types.Tpackage _
      | Types.Tfunctor _ | Types.Tlink _ | Types.Tsubst _ -> None
    in
    { representation; parameters; result; structure }
  in
  let value_shape name expression =
    try language_shape 0 expression with
    | Error ({ message; _ } : error) -> fail (name ^ ": " ^ message)
    | Cmi_type.Error message -> fail (name ^ ": " ^ message)
    | Invalid_argument message -> fail (name ^ ": " ^ message)
    | Stack_overflow -> fail (name ^ ": CMI type exceeded the structured walk")
  in
  let entries = List.filter_map (fun item -> match item with
    | Types.Sig_value (id, description, _) -> Some (Ident.name id, `Value description.Types.val_type)
    | Types.Sig_module (_, _, { Types.md_type = Types.Mty_alias _; _ }, _, _) -> None
    | Types.Sig_module (id, _, _, _, _) -> Some (Ident.name id, `Module)
    | Types.Sig_typext (id, extension, _, _) -> Some (Ident.name id, `Exception (id, extension))
    | _ -> None) cmi.cmi_sign
  in
  let runtime_names = List.map fst entries in
  let expected_names = List.mapi (fun ordinal name -> ordinal, name) runtime_names in
  if List.mapi (fun ordinal (item : Unit_info.export) -> ordinal, item.source_name) info.exports <> expected_names then
    fail (Printf.sprintf
      "CMW export identities/order differ from the actual CMI signature: CMW [%s], CMI [%s]"
      (info.exports |> List.map (fun (item : Unit_info.export) -> item.source_name) |> String.concat ";")
      (List.mapi (fun ordinal name -> Printf.sprintf "%d:%s" ordinal name) runtime_names |> String.concat ";"));
  let expected_identities = List.mapi (fun ordinal (name, _) ->
    info.module_name, Printf.sprintf "%s/%d" name ordinal) entries
  in
  if List.map (fun (identity : Unit_info.type_identity) ->
    identity.scope, identity.identity) info.type_identities <> expected_identities then
    fail "CMW type identities differ from deterministic CMI export order";
  List.iter (fun (signature : Unit_info.signature) ->
    if signature.owner <> info.module_name then fail "CMW signature owner differs from the source unit";
    if not (List.exists (fun (item : Unit_info.export) -> item.source_name = signature.export_name) info.exports)
    then fail ("CMW signature names a missing export: " ^ signature.export_name)) info.signatures;
  let values = List.map2 (fun (item : Unit_info.export) identity ->
    let language, expression = match List.assoc item.source_name entries with
      | `Value expression ->
          value_shape item.source_name expression, Some expression
      | `Exception (id, (extension : Types.extension_constructor)) ->
          if extension.ext_ret_type <> None then
            fail "GADT exception result types are outside the bounded source slice";
          let arguments = match extension.ext_args with
            | Types.Cstr_tuple expressions ->
                List.map canonical expressions
            | Types.Cstr_record _ -> fail "record exception payloads require an explicit record ABI"
          in
          opaque (Printf.sprintf "exception:cmi:%s.%s@%s(%s)" info.module_name (Ident.name id)
            own_digest (String.concat "," arguments)), None
      | `Module ->
          opaque (Printf.sprintf "module-structure:cmi:%s.%s@%s;alias-relationship=unknown"
            info.module_name item.source_name own_digest), None
    in
    let signature = List.find_opt (fun (candidate : Unit_info.signature) ->
      candidate.owner = info.module_name && candidate.export_name = item.source_name) info.signatures
    in
    let stage = match item.value_kind, signature, language.result with
     | `Eqref, None, None -> None
     | _, Some _, None ->
         fail ("CMW invents a function signature for non-function CMI value " ^ item.source_name)
     | `Closure, None, None ->
         fail ("CMW marks a non-function CMI value as Closure: " ^ item.source_name)
     | `Eqref, _, Some _ ->
         fail ("CMW function export lacks Closure value provenance: " ^ item.source_name)
     | `Closure, None, Some _ ->
         fail ("CMW function export lacks a typed signature: " ^ item.source_name)
     | `Closure, Some signature, Some _ ->
         let expression = match expression with
          | Some expression -> expression
          | None -> fail ("CMW invents a function signature for non-function CMI value " ^ item.source_name)
         in
         if signature.convention <> call_convention then fail "CMW closure call convention differs from typed CMW v2";
         let runtime_arity = List.length signature.parameters in
         if runtime_arity < 1 || runtime_arity > 16 ||
            signature.parameters <> List.map (fun _ -> "eqref") signature.parameters then
           fail ("CMI/CMW closure parameter relation differs for " ^ item.source_name);
         if signature.results <> ["eqref"] then fail ("CMI/CMW closure result relation differs for " ^ item.source_name);
         if signature.language_parameters <> language.parameters then
           fail ("CMI/CMW canonical arrow parameter relation differs for " ^ item.source_name);
         if runtime_arity > List.length language.parameters then
           fail ("CMW source-stage arity exceeds the actual CMI arrow count: " ^ item.source_name);
         let rec residual remaining expression =
           if remaining = 0 then canonical expression
           else match Types.get_desc expression with
             | Types.Tarrow (Asttypes.Nolabel, _, result, _) -> residual (remaining - 1) result
             | Types.Tarrow _ -> fail ("labelled/optional source stage: " ^ item.source_name)
             | _ -> fail ("CMW source-stage arity exceeds the actual CMI arrow count: " ^ item.source_name)
         in
         let language_result = residual runtime_arity expression in
         if not (String.equal signature.language_result language_result) then
           fail ("CMI/CMW canonical arrow result relation differs for " ^ item.source_name);
         Some (runtime_arity, language_result)
    in
    if identity.Unit_info.representation <> language.representation then
      fail (Printf.sprintf "CMW canonical language type differs from the actual CMI: %s (CMW %S, CMI %S)"
        item.source_name identity.representation language.representation);
    let arity, language_result = match stage with
      | None -> None, None
      | Some (arity, language_result) -> Some arity, Some language_result
    in
    (match List.assoc item.source_name entries with
    | `Value expression ->
        let shape = List.find (fun (shape : Unit_info.export_shape) ->
          shape.source_name = item.source_name) info.export_shapes in
        (match Wasm_shape.Cmi_provenance.validate ~owner:info.module_name ~records expression
                 ({ Shape.shape = shape.shape; stages = shape.stages; nested = shape.nested } : Shape.value) with
        | None -> ()
        | Some message -> fail ("CMW callable provenance disagrees with actual CMI for " ^ item.source_name ^ ": " ^ message))
    | `Module | `Exception _ -> ());
    { source_name = item.source_name; language_type = language.representation;
      language_shape = language; arity; language_result })
    info.exports info.type_identities
  in
  { module_name = info.module_name; values;
    local_cmi_checked = true;
    transitive_type_closure_checked = false;
    type_closure_unknown = "bounded CMI closure: missing, inconsistent, or over-limit transitive signatures remain unresolved" }

let find_value checked name = List.find_opt (fun value -> value.source_name = name) checked.values

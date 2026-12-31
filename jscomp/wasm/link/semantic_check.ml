open Unit_info

module String_map = Map.Make (String)

type error = { message : string }
exception Error of error

let pp_error ppf { message } = Format.pp_print_string ppf message
let error_to_string error = Format.asprintf "%a" pp_error error
let fail message = raise (Error { message })

let tag_namespace module_name = "melange.unit." ^ module_name
let native_exception (info : Unit_info.t) =
  match List.filter (fun (tag : tag_signature) -> tag.export_name = "ocaml_exception") info.tags with
  | [ tag ] -> tag
  | [] -> fail ("unit " ^ info.module_name ^ " lacks its one native OCaml exception tag declaration")
  | _ -> fail ("unit " ^ info.module_name ^ " has ambiguous native OCaml exception declarations")

let exception_tag_dependency info =
  let tag = native_exception info in
  if tag.owner = tag_namespace info.module_name then None
  else if String.starts_with ~prefix:"melange.unit." tag.owner && tag.owner <> "melange.unit." then
    Some (String.sub tag.owner (String.length "melange.unit.") (String.length tag.owner - String.length "melange.unit."))
  else Some "<invalid-owner>"

let registration_name info = "register_" ^ info.Unit_info.module_name

let require_equal info label expected actual =
  if expected <> actual then fail (Printf.sprintf "unit %s has inconsistent %s" info.Unit_info.module_name label)

let validate_units units =
  let table = List.fold_left (fun table (info : Unit_info.t) ->
    if String_map.mem info.module_name table then fail ("duplicate CMW unit " ^ info.module_name);
    String_map.add info.module_name info table) String_map.empty units
  in
  let representative = match units with
    | [] -> fail "no CMW units supplied"
    | info :: _ -> info
  in
  let canonical_roots = List.map (fun (info : Unit_info.t) -> info.canonical_root) units in
  if List.length (List.sort_uniq String.compare canonical_roots) <> List.length canonical_roots then
    fail "duplicate compiler canonical_root identity across units";
  List.iter (fun (info : Unit_info.t) -> ignore (native_exception info)) units;
  List.iter (fun (info : Unit_info.t) ->
    require_equal info "report ABI" representative.report_abi info.report_abi;
    require_equal info "compiler syntax" representative.compiler_syntax info.compiler_syntax;
    require_equal info "nominal root layout" representative.root_layout info.root_layout;
    require_equal info "integer representation" representative.integer_representation info.integer_representation;
    match representative.compiler_revision, info.compiler_revision with
    | Known expected, Known actual when expected <> "" && expected = actual -> ()
    | Known expected, Known actual -> fail (Printf.sprintf "unit %s compiler revision %S differs from %S" info.module_name actual expected)
    | Unknown reason, _ | _, Unknown reason -> fail (Printf.sprintf "unit %s has unknown compiler revision: %s" info.module_name reason))
    units;
  List.iter (fun (info : Unit_info.t) ->
    let noted_signatures = Hashtbl.create 17 in
    List.iter (fun (signature : signature) ->
      let key = signature.owner, signature.export_name in
      if Hashtbl.mem noted_signatures key then
        fail (Printf.sprintf "unit %s has duplicate signature %s.%s"
          info.module_name signature.owner signature.export_name);
      Hashtbl.add noted_signatures key ();
      if signature.parameters = [] || signature.parameters <> List.map (fun _ -> "eqref") signature.parameters
         || List.length signature.parameters > 16
         || List.length signature.language_parameters < List.length signature.parameters
         || List.length signature.language_parameters > 16
         || signature.language_result = "" || signature.results <> ["eqref"]
      then fail (Printf.sprintf "unit %s has inconsistent CMW v2 signature %s"
        info.module_name signature.export_name))
      info.signatures;
    let own = List.filter (fun (registration : registration) ->
      registration.import_module = info.module_name) info.registration_table
    in
    (match own with
    | [ registration ] ->
        if registration.import_name <> info.module_name ||
           registration.export_name <> info.root_global_export ||
           registration.function_name <> registration_name info || registration.arity <> 1
        then fail ("unit " ^ info.module_name ^ " has an invalid own registration declaration")
    | [] -> fail ("unit " ^ info.module_name ^ " lacks its canonical registration declaration")
    | _ -> fail ("unit " ^ info.module_name ^ " has multiple own registration declarations"));
    List.iter (fun (registration : registration) ->
      if registration.import_module <> info.module_name then begin
        let provider = match String_map.find_opt registration.import_module table with
          | Some provider -> provider
          | None -> fail ("unit " ^ info.module_name ^ " references missing registration provider " ^ registration.import_module)
        in
        if registration.export_name = provider.root_global_export then begin
          if registration.import_name <> provider.module_name ||
             registration.function_name <> registration_name provider || registration.arity <> 1 then
            fail (Printf.sprintf "root register/import arity mismatch: %s imports %s.%s"
              info.module_name provider.module_name registration.import_name)
        end else begin
          if not (List.exists (fun (export : export) -> export.source_name = registration.export_name) provider.exports) then
            fail (Printf.sprintf "unit %s imports undeclared shared export %s from %s"
              info.module_name registration.export_name provider.module_name);
          let expected = match List.find_opt (fun (signature : signature) ->
            signature.export_name = registration.export_name) provider.signatures with
            | Some expected -> expected
            | None -> fail (Printf.sprintf "unit %s imports a non-function or untyped shared export %s from %s"
              info.module_name registration.export_name provider.module_name)
          in
          if not (List.exists (fun (export : export) ->
            export.source_name = registration.export_name && export.value_kind = `Closure)
            provider.exports) then
            fail (Printf.sprintf "unit %s imports a shared export without Closure value provenance: %s.%s"
              info.module_name provider.module_name registration.export_name);
          if expected.parameters = [] || List.length expected.parameters <> registration.arity || expected.results <> [ "eqref" ] then
            fail (Printf.sprintf "cross-unit closure ABI/arity differs: %s imports %s.%s"
              info.module_name provider.module_name registration.export_name)
        end
      end) info.registration_table)
    units;
  table

let validate_tag_chain table (consumer : Unit_info.t) =
  let rec walk visited (current : Unit_info.t) =
    if List.mem current.module_name visited then
      fail ("native tag owner cycle: " ^ String.concat " -> " (List.rev (current.module_name :: visited)));
    let tag = native_exception current in
    if tag.owner = tag_namespace current.module_name then ()
    else if not (String.starts_with ~prefix:"melange.unit." tag.owner) then
      fail ("unit " ^ current.module_name ^ " has unknown native tag owner " ^ tag.owner)
    else begin
      let module_name = String.sub tag.owner (String.length "melange.unit.")
        (String.length tag.owner - String.length "melange.unit.") in
      if module_name = "" then fail ("unit " ^ current.module_name ^ " has empty native tag provider identity");
      if not (List.exists (fun (required : required_global) ->
        required.kind = Module_root && required.module_name = module_name) current.required_globals)
      then begin
        let explicit_reexport = List.exists (fun (required : required_global) ->
          if required.kind <> Module_root then false
          else match String_map.find_opt required.module_name table with
            | Some provider -> (native_exception provider).owner = tag.owner
            | None -> false) current.required_globals
        in
        if not explicit_reexport then
          fail (Printf.sprintf "native tag provider %s for %s lacks a direct root or matching explicit re-export root chain"
            module_name current.module_name)
      end;
      let provider = try String_map.find module_name table with Not_found ->
        fail (Printf.sprintf "native tag provider %s for %s has no CMW unit" module_name current.module_name)
      in
      let provider_tag = native_exception provider in
      if provider_tag.export_name <> tag.export_name || provider_tag.payload <> tag.payload then
        fail (Printf.sprintf "native tag signature mismatch: %s expects %s, provider %s declares %s"
          current.module_name tag.owner provider.module_name provider_tag.owner);
      walk (current.module_name :: visited) provider
    end
  in
  walk [] consumer

let validate_with_dependencies units roots =
  let table = validate_units units in
  let plan = Graph.plan units ~roots in
  List.iter (fun (consumer : Unit_info.t) ->
    (* Validate the declared kind itself before the root obligation implied
       by an independent native-tag chain masks a malformed declaration. *)
    List.iter (fun (required : required_global) ->
      let provider = try String_map.find required.module_name table with Not_found ->
        fail (Printf.sprintf "unit %s has missing %s provider %s" consumer.module_name
          (match required.kind with Module_root -> "root" | Exception_symbol -> "exception") required.module_name)
      in
      match required.kind with
      | Module_root ->
          require_equal provider "canonical root global export" provider.root_global_export required.export_name;
          let matching = List.filter (fun (registration : registration) ->
            registration.import_module = required.module_name &&
            registration.export_name = required.export_name &&
            registration.import_name = required.module_name &&
            registration.function_name = registration_name provider && registration.arity = 1)
            consumer.registration_table
          in
          if List.length matching <> 1 then
            fail (Printf.sprintf "unit %s requires exactly one typed root registration for %s.%s; found %d"
              consumer.module_name required.module_name required.export_name (List.length matching))
      | Exception_symbol ->
          let declaration = List.find_opt (fun (tag : tag_signature) -> tag.export_name = required.export_name) consumer.tags in
          let definition = List.find_opt (fun (tag : tag_signature) -> tag.export_name = required.export_name) provider.tags in
          (match declaration, definition with
           | Some declaration, Some definition when declaration = definition -> ()
           | Some _, Some _ -> fail (Printf.sprintf "native tag payload/owner differs for %s.%s" required.module_name required.export_name)
           | None, _ -> fail (Printf.sprintf "unit %s lacks imported native tag signature %s" consumer.module_name required.export_name)
           | _, None -> fail (Printf.sprintf "provider %s lacks canonical tag %s" provider.module_name required.export_name)))
      consumer.required_globals;
    validate_tag_chain table consumer)
    plan.instantiation_order;
  plan

let validate units =
  let roots = List.map (fun (info : Unit_info.t) -> info.module_name) units in
  validate_with_dependencies units roots

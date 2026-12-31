open Unit_info

module String_map = Map.Make (String)

type pair = Unit_info.t * Artifact_manifest.artifact_unit

type assurance =
  | Synthetic_metadata_only
  | Bounded_cmi of Cmi_check.t list

type artifact = { info : Unit_info.t; trusted : Artifact_manifest.artifact_unit }
type import_kind = Function | Global | Tag
type import_edge = {
  consumer : string;
  provider : string;
  import_name : string;
  provider_export : string;
  kind : import_kind;
}

type t = { plan : Graph.plan; artifacts : (string * artifact) list; imports : import_edge list }

let fail message = raise (Semantic_check.Error { message })
let initialization_order t = List.map (fun (info : Unit_info.t) -> info.module_name) t.plan.initialization_order
let instantiation_order t = List.map (fun (info : Unit_info.t) -> info.module_name) t.plan.instantiation_order

let prepare pairs ~roots =
  let infos = List.map fst pairs in
  let plan = Semantic_check.validate_with_dependencies infos roots in
  let trusted = List.fold_left (fun table ((info : Unit_info.t), artifact) ->
    if String_map.mem info.module_name table then fail ("duplicate artifact record for " ^ info.module_name);
    String_map.add info.module_name artifact table) String_map.empty pairs
  in
  let artifacts = List.map (fun (info : Unit_info.t) ->
    let artifact = try String_map.find info.module_name trusted with Not_found ->
      fail ("missing trusted artifact digest record for " ^ info.module_name)
    in
    info.module_name, { info; trusted = artifact }) plan.instantiation_order
  in
  let imports = List.concat_map (fun (consumer : Unit_info.t) ->
    let registrations = List.filter_map (fun (registration : registration) ->
      if registration.import_module = consumer.module_name then None
      else
        let provider = match List.assoc_opt registration.import_module artifacts with
          | Some provider -> provider
          | None -> fail ("missing provider record for " ^ registration.import_module)
        in
        if registration.export_name = provider.info.root_global_export &&
           registration.function_name = "register_" ^ provider.info.module_name
        then None
        else Some { consumer = consumer.module_name; provider = registration.import_module;
          import_name = registration.import_name; provider_export = registration.function_name; kind = Function })
      consumer.registration_table
    in
    let root_imports = List.concat_map (fun (required : required_global) ->
      match required.kind with
      | Exception_symbol -> []
      | Module_root ->
          let provider = match List.assoc_opt required.module_name artifacts with
            | Some provider -> provider
            | None -> fail ("missing root provider record for " ^ required.module_name)
          in
          [ { consumer = consumer.module_name; provider = required.module_name;
              import_name = required.export_name; provider_export = provider.info.root_global_export; kind = Global };
            { consumer = consumer.module_name; provider = required.module_name;
              import_name = "register_" ^ required.module_name;
              provider_export = "register_" ^ required.module_name; kind = Function };
            { consumer = consumer.module_name; provider = required.module_name;
              import_name = provider.info.initialization_export;
              provider_export = provider.info.initialization_export; kind = Function } ])
      consumer.required_globals
    in
    let tags = List.filter_map (fun (required : required_global) ->
      match required.kind with
      | Exception_symbol -> Some { consumer = consumer.module_name; provider = required.module_name;
          import_name = required.export_name; provider_export = required.export_name; kind = Tag }
      | Module_root -> None) consumer.required_globals
    in
    let dependent_exception = match Semantic_check.exception_tag_dependency consumer with
      | Some owner when owner <> "<invalid-owner>" ->
          let owner_tag = Semantic_check.native_exception consumer in
          let provider =
            if List.exists (fun (required : required_global) ->
              required.kind = Module_root && required.module_name = owner) consumer.required_globals
            then owner
            else
              let aliases = List.filter_map (fun (required : required_global) ->
                match required.kind with
                | Exception_symbol -> None
                | Module_root ->
                    let candidate = List.assoc_opt required.module_name artifacts in
                    (match candidate with
                     | Some artifact when (Semantic_check.native_exception artifact.info).owner = owner_tag.owner ->
                         Some required.module_name
                     | _ -> None)) consumer.required_globals
              in
              (match aliases with provider :: _ -> provider | [] -> owner)
          in
          [ { consumer = consumer.module_name; provider;
              import_name = "ocaml_exception"; provider_export = "ocaml_exception"; kind = Tag } ]
      | _ -> []
    in
    registrations @ root_imports @ tags @ dependent_exception)
    (List.map (fun (_, artifact) -> artifact.info) artifacts)
  in
  let seen = Hashtbl.create 17 in
  let imports = List.filter (fun edge ->
    let key = edge.consumer ^ "\000" ^ edge.provider ^ "\000" ^ edge.import_name ^ "\000" ^
      match edge.kind with Function -> "function" | Global -> "global" | Tag -> "tag" in
    if Hashtbl.mem seen key then false else begin Hashtbl.add seen key (); true end) imports
  in
  { plan; artifacts; imports }

let absolute path = if Filename.is_relative path then Filename.concat (Sys.getcwd ()) path else path

let json_string output text =
  Buffer.add_char output '"';
  String.iter (fun character ->
    match character with
    | '"' -> Buffer.add_string output "\\\""
    | '\\' -> Buffer.add_string output "\\\\"
    | '\b' -> Buffer.add_string output "\\b"
    | '\012' -> Buffer.add_string output "\\f"
    | '\n' -> Buffer.add_string output "\\n"
    | '\r' -> Buffer.add_string output "\\r"
    | '\t' -> Buffer.add_string output "\\t"
    | character when Char.code character < 0x20 -> Buffer.add_string output (Printf.sprintf "\\u%04x" (Char.code character))
    | character -> Buffer.add_char output character) text;
  Buffer.add_char output '"'

let array encode output values =
  Buffer.add_char output '[';
  List.iteri (fun index value ->
    if index > 0 then Buffer.add_char output ',';
    encode output value) values;
  Buffer.add_char output ']'

let field output ~first name encode value =
  if not first then Buffer.add_char output ',';
  json_string output name;
  Buffer.add_char output ':';
  encode value

let bool output value = Buffer.add_string output (if value then "true" else "false")
let int output value = Buffer.add_string output (string_of_int value)
let string output = json_string output

let namespace module_name = "melange.unit." ^ module_name
let import_kind = function Function -> "function" | Global -> "global" | Tag -> "tag"

(** Serialize only the result of CMI validation.  Nested arrows are never
    turned into a call signature for a structured value. *)
let rec language_shape_json output (shape : Cmi_check.language_type) =
  Buffer.add_char output '{';
  field output ~first:true "representation" (fun () -> string output shape.representation) ();
  field output ~first:false "parameters" (fun () -> array string output shape.parameters) ();
  field output ~first:false "result" (fun () -> match shape.result with
    | None -> Buffer.add_string output "null"
    | Some result -> string output result) ();
  field output ~first:false "structure" (fun () -> match shape.structure with
    | None -> Buffer.add_string output "null"
    | Some structure ->
        Buffer.add_char output '{';
        (match structure with
         | Cmi_check.List element ->
             field output ~first:true "kind" (fun () -> string output "list") ();
             field output ~first:false "element" (fun () -> language_shape_json output element) ()
         | Cmi_check.Tuple elements ->
             field output ~first:true "kind" (fun () -> string output "tuple") ();
             field output ~first:false "elements" (fun () -> array language_shape_json output elements) ()
         | Cmi_check.Record record ->
             field output ~first:true "kind" (fun () -> string output "record") ();
             field output ~first:false "path" (fun () -> string output record.path) ();
             field output ~first:false "constructor_name" (fun () -> string output record.constructor_name) ();
             field output ~first:false "fields" (fun () ->
               array (fun output (record_field : Cmi_check.record_field) ->
                 Buffer.add_char output '{';
                 field output ~first:true "label" (fun () -> string output record_field.label) ();
                 field output ~first:false "ordinal" (fun () -> int output record_field.ordinal) ();
                 field output ~first:false "mutable" (fun () -> bool output record_field.mutable_) ();
                 field output ~first:false "type" (fun () -> language_shape_json output record_field.field_type) ();
                 Buffer.add_char output '}') output record.fields) ());
        Buffer.add_char output '}') ();
  Buffer.add_char output '}'

let render_manifest t assurance =
  let output = Buffer.create 16384 in
  Buffer.add_char output '{';
  field output ~first:true "format" (fun () -> string output "melange-wasm-host-v1") ();
  field output ~first:false "source_acceptance" (fun () -> bool output false) ();
  field output ~first:false "assurance" (fun () -> string output
    (match assurance with Synthetic_metadata_only -> "synthetic-metadata-only" | Bounded_cmi _ -> "bounded-cmi")) ();
  field output ~first:false "requested_roots" (fun () -> array string output t.plan.requested_roots) ();
  field output ~first:false "instantiation_order" (fun () -> array string output (instantiation_order t)) ();
  field output ~first:false "initialization_order" (fun () -> array string output (initialization_order t)) ();
  field output ~first:false "artifacts" (fun () -> array (fun output (_name, artifact) ->
    let info = artifact.info and trusted = artifact.trusted in
    Buffer.add_char output '{';
    field output ~first:true "module" (fun () -> string output info.module_name) ();
    field output ~first:false "cmw_path" (fun () -> string output (absolute trusted.cmw_path)) ();
    field output ~first:false "cmw_sha256" (fun () -> string output trusted.cmw_sha256) ();
    field output ~first:false "wasm_path" (fun () -> string output (absolute (Artifact_manifest.wasm_path trusted))) ();
    field output ~first:false "wasm_sha256" (fun () -> string output trusted.wasm_sha256) ();
    field output ~first:false "cmi_path" (fun () -> match info.cmi_path with
      | Known path -> string output (absolute path)
      | Unknown _ -> Buffer.add_string output "null") ();
    field output ~first:false "cmi_sha256" (fun () -> string output trusted.cmi_sha256) ();
    field output ~first:false "main_export" (fun () -> string output info.main_export) ();
    field output ~first:false "initialize_export" (fun () -> string output info.initialization_export) ();
    field output ~first:false "root_global_export" (fun () -> string output info.root_global_export) ();
    field output ~first:false "registration_export" (fun () -> string output ("register_" ^ info.module_name)) ();
    field output ~first:false "main_module_block_size" (fun () -> int output info.main_module_block_size) ();
    field output ~first:false "source_filename" (fun () -> match info.source_filename with
      | Known path -> string output path
      | Unknown reason -> string output ("unknown: " ^ reason)) ();
    field output ~first:false "unknowns" (fun () -> array string output info.unknowns) ();
    Buffer.add_char output '}') output t.artifacts) ();
  field output ~first:false "import_edges" (fun () -> array (fun output edge ->
    Buffer.add_char output '{';
    field output ~first:true "consumer" (fun () -> string output edge.consumer) ();
    field output ~first:false "provider" (fun () -> string output edge.provider) ();
    field output ~first:false "namespace" (fun () -> string output (namespace edge.provider)) ();
    field output ~first:false "import_name" (fun () -> string output edge.import_name) ();
    field output ~first:false "provider_export" (fun () -> string output edge.provider_export) ();
    field output ~first:false "kind" (fun () -> string output (import_kind edge.kind)) ();
    Buffer.add_char output '}') output t.imports) ();
  field output ~first:false "type_checks" (fun () ->
    match assurance with
    | Synthetic_metadata_only ->
        array (fun output (module_name, _) ->
          Buffer.add_char output '{';
          field output ~first:true "module" (fun () -> string output module_name) ();
          field output ~first:false "local_cmi_checked" (fun () -> bool output false) ();
          field output ~first:false "transitive_type_closure_checked" (fun () -> bool output false) ();
          field output ~first:false "unknown" (fun () -> string output "synthetic metadata is not source/compiler evidence") ();
          field output ~first:false "values" (fun () -> Buffer.add_string output "[]") ();
          Buffer.add_char output '}') output t.artifacts
    | Bounded_cmi checks ->
        array (fun output (module_name, _) ->
          let checked = match List.find_opt (fun (candidate : Cmi_check.t) -> candidate.module_name = module_name) checks with
            | Some checked -> checked
            | None -> fail ("missing bounded CMI result for " ^ module_name)
          in
          Buffer.add_char output '{';
          field output ~first:true "module" (fun () -> string output module_name) ();
          field output ~first:false "local_cmi_checked" (fun () -> bool output checked.local_cmi_checked) ();
          field output ~first:false "transitive_type_closure_checked" (fun () -> bool output checked.transitive_type_closure_checked) ();
          field output ~first:false "unknown" (fun () -> string output checked.type_closure_unknown) ();
          field output ~first:false "values" (fun () -> array (fun output (value : Cmi_check.value) ->
            Buffer.add_char output '{';
            field output ~first:true "source_name" (fun () -> string output value.source_name) ();
            field output ~first:false "language_type" (fun () -> string output value.language_type) ();
            field output ~first:false "language_parameters" (fun () ->
              array string output value.language_shape.parameters) ();
            field output ~first:false "language_result" (fun () ->
              match value.language_result with
              | None -> Buffer.add_string output "null"
              | Some result -> string output result) ();
            field output ~first:false "language_shape" (fun () -> language_shape_json output value.language_shape) ();
            field output ~first:false "arity" (fun () -> match value.arity with
              | None -> Buffer.add_string output "null"
              | Some arity -> int output arity) ();
            Buffer.add_char output '}') output checked.values) ();
          Buffer.add_char output '}') output t.artifacts) ();
  Buffer.add_string output "}\n";
  Buffer.contents output

let runner_js = {js|import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";

const manifest = JSON.parse(readFileSync(new URL("./link-manifest.json", import.meta.url), "utf8"));
function expect(condition, message) { if (!condition) throw new Error(message); }
expect(manifest.format === "melange-wasm-host-v1", "host/link-manifest version mismatch");
expect(manifest.source_acceptance === false, "bounded composer must not claim source acceptance");
const artifacts = new Map(manifest.artifacts.map(unit => [unit.module, unit]));
const instances = new Map();
const roots = new Map();
let digestCount = 0;
let observerCount = 0;

for (const unit of manifest.artifacts) {
  for (const [kind, path, expected, cap] of [
    ["CMW", unit.cmw_path, unit.cmw_sha256, 1048576],
    ["Wasm", unit.wasm_path, unit.wasm_sha256, 16 * 1024 * 1024],
    ...(unit.cmi_path === null ? [] : [["CMI", unit.cmi_path, unit.cmi_sha256, 16 * 1024 * 1024]])
  ]) {
    expect(typeof path === "string" && path.length <= 4096, `${unit.module}: invalid ${kind} path`);
    const bytes = readFileSync(path);
    expect(bytes.length <= cap, `${unit.module}: ${kind} artifact exceeds cap`);
    expect(createHash("sha256").update(bytes).digest("hex").toLowerCase() === expected,
      `${unit.module}: ${kind} SHA-256 mismatch`);
    digestCount++;
  }
}

for (const name of manifest.instantiation_order) {
  const unit = artifacts.get(name);
  expect(unit !== undefined, `${name}: missing instantiation artifact`);
  const wasm = readFileSync(unit.wasm_path);
  expect(WebAssembly.validate(wasm), `${name}: native Wasm validation failed`);
  const compiled = new WebAssembly.Module(wasm);
  const edges = manifest.import_edges.filter(edge => edge.consumer === name);
  const imports = Object.create(null);
  for (const edge of edges) {
    expect(edge.kind === "function" || edge.kind === "global" || edge.kind === "tag",
      `${name}: unknown import kind ${edge.kind}`);
    const provider = instances.get(edge.provider);
    expect(provider !== undefined, `${name}: provider ${edge.provider} was not instantiated first`);
    const value = provider.exports[edge.provider_export];
    expect(value !== undefined, `${name}: provider ${edge.provider} lacks ${edge.provider_export}`);
    imports[edge.namespace] ??= Object.create(null);
    expect(imports[edge.namespace][edge.import_name] === undefined,
      `${name}: duplicate raw import ${edge.namespace}.${edge.import_name}`);
    imports[edge.namespace][edge.import_name] = value;
  }
  const declaredImports = WebAssembly.Module.imports(compiled);
  expect(declaredImports.length === edges.length,
    `${name}: raw import count differs from typed manifest (${declaredImports.length} vs ${edges.length})`);
  for (const descriptor of declaredImports) {
    expect(edges.some(edge => edge.namespace === descriptor.module && edge.import_name === descriptor.name &&
      edge.kind === descriptor.kind),
      `${name}: undeclared/ill-typed raw import ${descriptor.module}.${descriptor.name}:${descriptor.kind}`);
  }
  const exports = new WebAssembly.Instance(compiled, imports).exports;
  expect(typeof exports[unit.registration_export] === "function", `${name}: missing canonical registration export`);
  expect(typeof exports[unit.initialize_export] === "function", `${name}: missing explicit initialization export`);
  expect(typeof exports[unit.main_export] === "function", `${name}: missing canonical root constructor/main export`);
  expect(exports[unit.root_global_export] instanceof WebAssembly.Global, `${name}: missing unit-root global`);
  instances.set(name, { exports, compiled });
}

for (const name of manifest.initialization_order) {
  expect(instances.has(name), `${name}: initialization lacks its instance`);
  expect(!roots.has(name), `${name}: duplicate host initialization`);
  const unit = artifacts.get(name);
  const root = instances.get(name).exports[unit.main_export]();
  expect(root !== null && root !== undefined, `${name}: root constructor returned null`);
  roots.set(name, root);
}
for (const name of manifest.initialization_order) {
  const unit = artifacts.get(name);
  const exports = instances.get(name).exports;
  if (exports.__melange_link_check !== undefined) {
    expect(typeof exports.__melange_link_check === "function", `${name}: observer is not a typed function`);
    expect(exports.__melange_link_check() === 1, `${name}: internal typed behavior check failed`);
    observerCount++;
  }
}
export const __melange_wasm_composition = Object.freeze({ instances, roots, manifest });
console.log(JSON.stringify({ status: "composition-observed", source_acceptance: false,
  assurance: manifest.assurance, roots: roots.size, initialization_order: manifest.initialization_order,
  digests: digestCount, internal_observers: observerCount }));
|js}

let render t assurance = render_manifest t assurance, runner_js

let write directory name contents =
  if not (Sys.is_directory directory) then invalid_arg "composition output directory must already exist";
  let path = Filename.concat directory name in
  let channel = open_out_bin path in
  try output_string channel contents; close_out channel with
  | exn -> close_out_noerr channel; raise exn

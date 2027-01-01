open Wasm_link

let usage = "usage: melange_wasm_link validate INPUT.mwlink | melange_wasm_link compose INPUT.mwlink EXISTING_OUTPUT_DIRECTORY"

let load path =
  let manifest = Artifact_manifest.read_file path in
  let pairs = Artifact_manifest.resolve_unit_paths ~manifest_path:path manifest in
  pairs, manifest.roots

let verify_wasm_pairs pairs =
  List.iter
    (fun ((info : Unit_info.t), (artifact : Artifact_manifest.artifact_unit)) ->
      ignore info;
      let wasm_path = Artifact_manifest.wasm_path artifact in
      Wasm_shape.Cmw_wasm.verify_unit ~cmw_path:artifact.cmw_path ~wasm_path ())
    pairs

let validate path =
  let pairs, roots = load path in
  ignore (List.map (fun (info, _) -> Cmi_check.verify info) pairs);
  let composed = Composer.prepare pairs ~roots in
  verify_wasm_pairs pairs;
  Printf.printf "METADATA_VALID source_acceptance=false instantiation=[%s] initialization=[%s]\n"
    (String.concat ";" (Composer.instantiation_order composed))
    (String.concat ";" (Composer.initialization_order composed))

let digest kind path expected =
  let actual = Sha256.file path in
  if actual <> expected then
    raise (Semantic_check.Error { message = Printf.sprintf "%s SHA-256 mismatch for %s: expected %s, actual %s" kind path expected actual })

let verify_artifacts pairs =
  List.iter (fun (info, (artifact : Artifact_manifest.artifact_unit)) ->
    digest "CMW" artifact.cmw_path artifact.cmw_sha256;
    digest "Wasm" (Artifact_manifest.wasm_path artifact) artifact.wasm_sha256;
    match info.Unit_info.cmi_path with
    | Known path -> digest "CMI" path artifact.cmi_sha256
    | Unknown reason ->
        raise (Cmi_check.Error { source = info.Unit_info.module_name; message = "CMI provenance unavailable: " ^ reason }))
    pairs

let compose path output_directory =
  let pairs, roots = load path in
  let composed = Composer.prepare pairs ~roots in
  verify_artifacts pairs;
  let checked = List.map (fun (info, _) -> Cmi_check.verify info) pairs in
  verify_wasm_pairs pairs;
  let manifest, runner = Composer.render composed (Bounded_cmi checked) in
  Composer.write output_directory "link-manifest.json" manifest;
  Composer.write output_directory "run.mjs" runner;
  Printf.printf "COMPOSITION_GENERATED source_acceptance=false hashes_in_host_preflight=true manifest=%s runner=%s\n"
    (Filename.concat output_directory "link-manifest.json") (Filename.concat output_directory "run.mjs")

let report = function
  | Unit_info.Error error -> Unit_info.error_to_string error
  | Graph.Error error -> Graph.error_to_string error
  | Cmi_check.Error error -> Cmi_check.error_to_string error
  | Wasm_shape.Cmw_wasm.Error error -> Wasm_shape.Cmw_wasm.error_to_string error
  | Artifact_manifest.Error error -> Artifact_manifest.error_to_string error
  | Semantic_check.Error error -> Semantic_check.error_to_string error
  | Sys_error message -> message
  | Invalid_argument message -> message
  | exn -> raise exn

let () =
  try
    match Array.to_list Sys.argv with
    | [ _; "validate"; path ] -> validate path
    | [ _; "compose"; path; output ] -> compose path output
    | _ -> prerr_endline usage; exit 64
  with exn -> prerr_endline ("melange-wasm-link: " ^ report exn); exit 2

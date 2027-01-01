open Melange_compiler_libs

let output_directory = ref None
let enabled () = Option.is_some !output_directory

let fail message = raise (Arg.Bad ("experimental Wasm lowering: " ^ message))

let configure = function
  | None -> output_directory := None
  | Some directory ->
      if Melange_wasm_capture.enabled () then
        fail "Lambda capture and Wasm lowering are mutually exclusive";
      let valid = try Sys.is_directory directory with Sys_error _ -> false in
      if not valid then fail ("output directory does not exist or is not a directory: " ^ directory);
      output_directory := Some directory

let artifact_path directory module_name extension =
  if String.equal module_name "" || String.contains module_name '/' || String.contains module_name '\\' then
    fail ("invalid compilation-unit identity: " ^ module_name);
  Filename.concat directory (module_name ^ extension)

let write path bytes =
  let temporary = path ^ ".tmp" in
  try
    let channel = open_out_bin temporary in
    Fun.protect
      ~finally:(fun () -> close_out channel)
      (fun () -> output_string channel bytes);
    Sys.rename temporary path
  with Sys_error message ->
    (try Sys.remove temporary with Sys_error _ -> ());
    fail ("cannot write " ^ path ^ ": " ^ message)

let emit ~compiler_revision ~cmjs capture =
  match !output_directory with
  | None -> ()
  | Some directory ->
      let module_name =
        match capture.Melange_wasm_capture.module_name with
        | Known name -> name
        | Unknown { reason } -> fail ("missing module identity: " ^ reason)
        | Error { message } -> fail message
      in
      match
        Melange_wasm_lowering.lower ~artifact_directory:directory ~cmjs capture ()
      with
      | Error { location; message } ->
          Location.raise_errorf ~loc:location "Wasm lowering for %s: %s" module_name message
      | Ok (wasm, info) ->
          let info = { info with Melange_wasm_lowering.Unit_info.compiler_revision = Known compiler_revision } in
          let metadata =
            try Melange_wasm_lowering.Unit_info.encode info with
            | Melange_wasm_lowering.Unit_info.Error error ->
                Location.raise_errorf "Wasm lowering for %s: %s" module_name
                  (Melange_wasm_lowering.Unit_info.error_to_string error)
          in
          let wasm_path = artifact_path directory module_name ".wasm" in
          let cmw_path = artifact_path directory module_name ".cmw" in
          let wasm =
            try Wasm_shape.Cmw_wasm.embed ~source:wasm_path ~metadata wasm with
            | Wasm_shape.Cmw_wasm.Error error ->
                Location.raise_errorf "Wasm lowering for %s: %s" module_name
                  (Wasm_shape.Cmw_wasm.error_to_string error)
          in
          (* Writer/encoder/binding failures occur before either artifact is installed. *)
          write wasm_path wasm;
          write cmw_path metadata;
          Format.eprintf "[experimental-wasm] %s: validated unit bytes=%d cmw=%d@."
            module_name (String.length wasm) (String.length metadata)

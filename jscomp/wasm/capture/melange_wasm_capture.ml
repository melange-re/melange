open Melange_compiler_libs

type 'a evidence =
  | Known of 'a
  | Unknown of { reason : string }
  | Error of { message : string }

type t = {
  source_filename : string evidence;
  output_prefix : string evidence;
  module_name : string evidence;
  export_identifiers : Ident.t list;
  program : Lambda.program;
}

let snapshot ~source_filename ~output_prefix ~module_name ~export_identifiers
    program =
  {
    source_filename = Known source_filename;
    output_prefix = Known output_prefix;
    module_name = Known module_name;
    export_identifiers;
    program;
  }

let pp_string ppf value = Format.pp_print_string ppf (String.escaped value)

let pp_evidence pp_value ppf = function
  | Known value -> Format.fprintf ppf "known \"%a\"" pp_value value
  | Unknown { reason } -> Format.fprintf ppf "unknown \"%a\"" pp_string reason
  | Error { message } -> Format.fprintf ppf "error \"%a\"" pp_string message

let pp_ident = Ident.print

let pp_idents ppf idents =
  List.iteri
    (fun index ident -> Format.fprintf ppf "  %d: %a@," index pp_ident ident)
    idents

let pp ppf capture =
  Format.fprintf ppf "@[<v 0>format: melange-lambda-capture-v1@,";
  Format.fprintf ppf
    "status: complete simplified Lambda only; no WebAssembly was emitted@,";
  Format.fprintf ppf "source.filename: %a@,"
    (pp_evidence pp_string) capture.source_filename;
  Format.fprintf ppf "source.output_prefix: %a@,"
    (pp_evidence pp_string) capture.output_prefix;
  Format.fprintf ppf "source.module_name: %a@," (pp_evidence pp_string)
    capture.module_name;
  Format.fprintf ppf "program.module_ident: %a@," pp_ident
    capture.program.module_ident;
  Format.fprintf ppf "program.main_module_block_size: %d@,"
    capture.program.main_module_block_size;
  Format.fprintf ppf "program.required_globals.count: %d@,"
    (Ident.Set.cardinal capture.program.required_globals);
  Format.fprintf ppf "program.required_globals:@,";
  Ident.Set.iter
    (fun ident -> Format.fprintf ppf "  %a@," pp_ident ident)
    capture.program.required_globals;
  Format.fprintf ppf "exports.count: %d@,"
    (List.length capture.export_identifiers);
  Format.fprintf ppf "exports:@,%a" pp_idents capture.export_identifiers;
  Format.fprintf ppf "program.code:@,%a@]" Printlambda.program capture.program

let output_directory = ref None

let enabled () = Option.is_some !output_directory

let fail message = raise (Arg.Bad ("experimental Lambda capture: " ^ message))

let configure directory =
  match directory with
  | None -> output_directory := None
  | Some directory ->
      let is_directory =
        try Sys.is_directory directory with Sys_error _ -> false
      in
      if not is_directory then
        fail ("capture directory does not exist or is not a directory: " ^ directory);
      output_directory := Some directory

let diagnostic_path directory module_name =
  if
    String.equal module_name ""
    || String.equal module_name "."
    || String.equal module_name ".."
    || String.contains module_name '/'
    || String.contains module_name '\\'
  then fail ("invalid compilation-unit name for diagnostic path: " ^ module_name);
  Filename.concat directory (module_name ^ ".lambda-capture")

let capture ~source_filename ~output_prefix ~module_name ~export_identifiers
    program =
  match !output_directory with
  | None -> ()
  | Some directory ->
      let capture =
        snapshot ~source_filename ~output_prefix ~module_name ~export_identifiers
          program
      in
      let path = diagnostic_path directory module_name in
      (try
         let channel = open_out_bin path in
         Fun.protect
           ~finally:(fun () -> close_out channel)
           (fun () ->
             let formatter = Format.formatter_of_out_channel channel in
             Format.fprintf formatter "%a@?" pp capture;
             Format.pp_print_flush formatter ())
       with Sys_error message ->
         fail ("cannot write textual Lambda diagnostic " ^ path ^ ": " ^ message))

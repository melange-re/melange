open Melange_compiler_libs

type 'a evidence =
  | Known of 'a
  | Unknown of { reason : string }
  | Error of { message : string }

type pattern_annotation = {
  identity : Ident.t;
  uid : Types.Uid.t;
  constructor : Types.Uid.t;
  component : int;
  typ : Types.type_expr;
  value_kind : Lambda.value_kind;
}

type t = {
  source_filename : string evidence;
  output_prefix : string evidence;
  module_name : string evidence;
  export_identifiers : Ident.t list;
  local_types : (Ident.t * Types.type_expr) list;
  local_declaration_uids : (Ident.t * Types.Uid.t) list;
  typedtree : Typedtree.structure option;
  local_pattern_annotations : pattern_annotation list;
  program : Lambda.program;
}

(* Simplified Lambda retains the source binding identifiers but not their
   function types.  Retain the type assigned to each actual source-local
   binder, not every use-site instantiation or an arbitrary primitive result.
   No parallel parsing or source-text type recovery is involved. *)
let local_types typedtree =
  let bindings = ref [] in
  let add id ty = bindings := (id, ty) :: !bindings in
  let rec pat : type k. Tast_iterator.iterator -> k Typedtree.general_pattern -> unit =
    fun iterator pattern ->
      match pattern.pat_desc with
      | Typedtree.Tpat_value inner -> pat iterator (inner :> Typedtree.pattern)
      | Typedtree.Tpat_exception inner -> pat iterator inner
      | Typedtree.Tpat_var (id, _, _) ->
          add id pattern.pat_type;
          Tast_iterator.default_iterator.pat iterator pattern
      | Typedtree.Tpat_alias (_, id, _, _, ty) ->
          add id ty;
          Tast_iterator.default_iterator.pat iterator pattern
      | _ -> Tast_iterator.default_iterator.pat iterator pattern
  in
  let iterator = { Tast_iterator.default_iterator with pat } in
  iterator.Tast_iterator.structure iterator typedtree;
  List.rev !bindings

let local_pattern_annotations typedtree =
  let bindings = ref [] in
  let rec component constructor index (pattern : Typedtree.pattern) =
    let annotation identity uid =
      bindings :=
        { identity; uid; constructor; component = index;
          typ = pattern.Typedtree.pat_type;
          (* This is the same source pattern computation as
             [Matching.bind_alias]. It is deliberately independent of both the
             substituted CMI field and [Pfield]'s immediate/pointer kind. *)
          value_kind =
            Typeopt.value_kind pattern.Typedtree.pat_env pattern.Typedtree.pat_type }
        :: !bindings
    in
    match pattern.Typedtree.pat_desc with
    | Typedtree.Tpat_var (identity, _, uid) -> annotation identity uid
    | Typedtree.Tpat_alias (inner, identity, _, uid, _) ->
        annotation identity uid;
        component constructor index inner
    | _ -> ()
  in
  let pat : type k. Tast_iterator.iterator -> k Typedtree.general_pattern -> unit =
    fun iterator pattern ->
      (match pattern.pat_desc with
       | Typedtree.Tpat_construct (_, { cstr_uid; _ }, arguments, _) ->
           List.iteri (fun index argument ->
               component cstr_uid index argument)
             arguments
       | _ -> ());
      Tast_iterator.default_iterator.pat iterator pattern
  in
  let iterator = { Tast_iterator.default_iterator with pat } in
  iterator.Tast_iterator.structure iterator typedtree;
  List.rev !bindings

let snapshot ~source_filename ~output_prefix ~module_name ~export_identifiers
    ~typedtree program =
  let local_types = local_types typedtree in
  (* [Env.save_signature] can renumber local declaration identifiers. The
     compiler's declaration UID survives that saving substitution, whereas the
     source-local [Ident.t] stamp does not. Resolve every path in the actual
     Typedtree environment before serialization; lowering will compare this
     provenance with the checked CMI's declaration UID, never with a bare
     source name. Preserve nested paths in annotated function arguments too. *)
  let local_declaration_uids =
    let rec paths ty =
      match Types.get_desc ty with
      | Types.Tconstr (path, arguments, _) ->
          let own_declaration =
            match path with
            | Path.Pident id when not (Ident.persistent id) ->
                (try [id, (Env.find_type path typedtree.str_final_env).type_uid]
                 with Not_found -> [])
            | Path.Pident _ | Path.Pdot _ | Path.Papply _ | Path.Pextra_ty _ -> []
          in
          own_declaration @ List.concat_map paths arguments
      | Types.Tarrow (_, parameter, result, _) -> paths parameter @ paths result
      | Types.Ttuple elements -> List.concat_map (fun (_, element) -> paths element) elements
      | Types.Tpoly (body, _) | Types.Tsubst (body, _) -> paths body
      | Types.Tvar _ | Types.Tunivar _ | Types.Tobject _ | Types.Tfield _
      | Types.Tnil | Types.Tvariant _ | Types.Tpackage _ | Types.Tfunctor _
      | Types.Tlink _ | Types.Texpand _ -> []
    in
    List.concat_map (fun (_, ty) -> paths ty) local_types
  in
  {
    source_filename = Known source_filename;
    output_prefix = Known output_prefix;
    module_name = Known module_name;
    export_identifiers;
    local_types;
    local_declaration_uids;
    typedtree = Some typedtree;
    local_pattern_annotations = local_pattern_annotations typedtree;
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

let capture capture =
  match !output_directory with
  | None -> ()
  | Some directory ->
      let module_name =
        match capture.module_name with
        | Known name -> name
        | Unknown { reason } | Error { message = reason } -> fail reason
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

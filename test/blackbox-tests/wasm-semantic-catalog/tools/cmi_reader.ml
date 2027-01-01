(** Read vendor CMI identities without modifying or inferring the artifacts.
    The build pins [melange-compiler-libs] to the checked-in frontend. *)
let json_string text =
  let buffer = Buffer.create (String.length text + 8) in
  Buffer.add_char buffer '"';
  String.iter (function
    | '"' -> Buffer.add_string buffer "\\\""
    | '\\' -> Buffer.add_string buffer "\\\\"
    | '\n' -> Buffer.add_string buffer "\\n"
    | '\r' -> Buffer.add_string buffer "\\r"
    | '\t' -> Buffer.add_string buffer "\\t"
    | character when Char.code character < 32 ->
      Buffer.add_string buffer (Printf.sprintf "\\u%04x" (Char.code character))
    | character -> Buffer.add_char buffer character) text;
  Buffer.add_char buffer '"';
  Buffer.contents buffer

let field name value = json_string name ^ ":" ^ value
let record fields = "{" ^ String.concat "," fields ^ "}"

let declaration kind ident uid =
  let name = Ident.name ident in
  record
    [ field "kind" (json_string kind); field "name" (json_string name);
      field "uid" (json_string (Format.asprintf "%a" Shape.Uid.print uid)) ]

let declarations signature =
  List.concat_map (fun item ->
    match item with
    | Types.Sig_value (name, description, _) ->
      [ declaration "value" name description.val_uid ]
    | Types.Sig_type (name, description, _, _) ->
      [ declaration "type" name description.type_uid ]
    | Types.Sig_typext (name, description, _, _) ->
      [ declaration "extension" name description.ext_uid ]
    | Types.Sig_module (name, _, description, _, _) ->
      [ declaration "module" name description.md_uid ]
    | Types.Sig_modtype (name, description, _) ->
      [ declaration "module_type" name description.mtd_uid ]
    | Types.Sig_class (name, description, _, _) ->
      [ declaration "class" name description.cty_uid ]
    | Types.Sig_class_type (name, description, _, _) ->
      [ declaration "class_type" name description.clty_uid ]) signature

let () =
  let paths = ref [] in
  let include_dirs = ref [] in
  Arg.parse ["-I", Arg.String (fun path -> include_dirs := path :: !include_dirs), "DIR add a CMI search directory"]
    (fun path -> paths := path :: !paths)
    "cmi_reader [-I DIR] FILE.cmi ...: audited CMI identities as JSON";
  let directories = List.rev !include_dirs in
  let artifacts = !paths |> List.rev |> List.map (fun path ->
    Load_path.reset ();
    List.iter (Load_path.add_dir ~hidden:false) (Filename.dirname path :: directories);
    Env.reset_cache ();
    let cmi = Cmi_format.read_cmi path in
    let artifact = Unit_info.Artifact.from_filename path in
    let signature = Env.read_signature artifact in
    let own_crc = List.assoc_opt cmi.Cmi_format.cmi_name cmi.Cmi_format.cmi_crcs |> Option.join in
    let imports = List.map (fun (name, crc) -> record
      [ field "name" (json_string name);
        field "crc" (Option.fold ~none:"null" ~some:(fun digest ->
          json_string (Digest.to_hex digest)) crc) ])
      cmi.Cmi_format.cmi_crcs in
    record
      [ field "path" (json_string path);
        field "name" (json_string cmi.Cmi_format.cmi_name);
        field "owner_crc" (json_string (Digest.to_hex (Digest.file path)));
        field "signature_crc" (Option.fold ~none:"null" ~some:(fun digest ->
          json_string (Digest.to_hex digest)) own_crc);
        field "signature_reader" (json_string "Env.read_signature");
        field "declarations" ("[" ^ String.concat "," (declarations signature) ^ "]");
        field "imports" ("[" ^ String.concat "," imports ^ "]") ]) in
  print_endline ("[" ^ String.concat "," artifacts ^ "]")

open Melange_compiler_libs

exception Error of string

let fail message = raise (Error message)

module String_map = Map.Make (String)

let predef_name path =
  match Predef.find_type_constr path with
  | None -> None
  | Some kind ->
      Some
        (match kind with
        | `Int -> "int" | `Char -> "char" | `String -> "string"
        | `Bytes -> "bytes" | `Float -> "float"
        | `Continuation -> "continuation" | `Array -> "array"
        | `Nativeint -> "nativeint" | `Int32 -> "int32" | `Int64 -> "int64"
        | `Lazy_t -> "lazy_t" | `Extension_constructor -> "extension_constructor"
        | `Floatarray -> "floatarray" | `Iarray -> "iarray"
        | `Atomic_loc -> "atomic_loc" | `Todo_info -> "todo_info"
        | `Bool -> "bool" | `Unit -> "unit" | `Exn -> "exn"
        | `Eff -> "eff" | `List -> "list" | `Option -> "option")

let path_identity cmi own_types path =
  match predef_name path with
  | Some name -> "predef:" ^ name
  | None ->
      let root, local =
        match path with
        | Path.Pident id when Ident.Set.mem id own_types -> cmi.Cmi_format.cmi_name, true
        | Path.Pident id -> Ident.name id, false
        | Path.Pdot _ -> Ident.name (Path.head path), false
        | Path.Papply _ -> fail ("functor-application type path is unsupported: " ^ Path.name path)
        | Path.Pextra_ty _ -> fail ("extra constructor/type path is unsupported: " ^ Path.name path)
      in
      let suffix = Path.name path in
      let scoped =
        if local && not (String.starts_with ~prefix:(cmi.cmi_name ^ ".") suffix) then
          cmi.cmi_name ^ "." ^ suffix
        else suffix
      in
      let crcs =
        List.fold_left
          (fun table (name, digest) -> String_map.add name digest table)
          String_map.empty cmi.cmi_crcs
      in
      (match String_map.find_opt root crcs with
      | Some (Some digest) -> "cmi:" ^ scoped ^ "@" ^ Digest.BLAKE128.to_hex digest
      | Some None -> fail ("type path has no BLAKE128 identity: " ^ scoped)
      | None -> fail ("type path lacks an actual CMI CRC relationship: " ^ scoped))

let with_identity cmi expression labels =
  labels := 0;
  let own_types =
    List.fold_left
      (fun set item ->
        match item with
        | Types.Sig_type (id, _, _, _) -> Ident.Set.add id set | _ -> set)
      Ident.Set.empty cmi.Cmi_format.cmi_sign
  in
  let output = Buffer.create 128 in
  let add text =
    if Buffer.length output + String.length text > 65_536 then
      fail "language type identity exceeds 64 KiB";
    Buffer.add_string output text
  in
  let rec encode depth expression =
    incr labels;
    if !labels > 16_384 then fail "language type node count exceeds 16384";
    if depth > 128 then fail "language type nesting exceeds 128";
    match Types.get_desc expression with
    | Types.Tconstr (path, arguments, _) ->
        add "apply(";
        add (path_identity cmi own_types path);
        add ",[";
        encode_list depth arguments;
        add "])"
    | Types.Tarrow (Asttypes.Nolabel, parameter, result, _) ->
        add "arrow(";
        encode (depth + 1) parameter;
        add ",";
        encode (depth + 1) result;
        add ")"
    | Types.Tarrow _ -> fail "labelled/optional arrows are outside the typed call subset"
    | Types.Ttuple elements ->
        add "tuple(";
        List.iteri
          (fun index (label, element) ->
            if label <> None then fail "labelled tuple elements are outside the typed subset";
            if index > 0 then add ",";
            encode (depth + 1) element)
          elements;
        add ")"
    | Types.Texpand (expanded, abbreviation) ->
        add "expand(";
        add (path_identity cmi own_types abbreviation.abbr_path);
        add ",";
        encode (depth + 1) expanded;
        add ",[";
        encode_list depth abbreviation.abbr_args;
        add "])"
    | Types.Tvar _ -> fail "polymorphic type variables must be explicitly instantiated before Wasm linking"
    | Types.Tpoly (body, []) ->
        add "poly0(";
        encode (depth + 1) body;
        add ")"
    | Types.Tpoly _ -> fail "polymorphic Tpoly relationships require explicit instantiation"
    | Types.Tunivar _ -> fail "universal type variables must be explicitly instantiated before Wasm linking"
    | Types.Tobject _ | Types.Tfield _ | Types.Tnil | Types.Tvariant _
    | Types.Tpackage _ | Types.Tfunctor _ | Types.Tlink _ | Types.Tsubst _ ->
        fail "unsupported Types.type_expr relationship; refusing untyped admission"
  and encode_list depth expressions =
    List.iteri
      (fun index expression ->
        if index > 0 then add ",";
        encode (depth + 1) expression)
      expressions
  in
  encode 0 expression;
  Buffer.contents output

let render cmi expression = with_identity cmi expression (ref 0)
let canonical = render

let module_alias cmi path =
  let own_types =
    List.fold_left
      (fun set item ->
        match item with
        | Types.Sig_type (id, _, _, _) -> Ident.Set.add id set | _ -> set)
      Ident.Set.empty cmi.Cmi_format.cmi_sign
  in
  "module-alias(" ^ path_identity cmi own_types path ^ ")"

let language cmi expression =
  let labels = ref 0 in
  let rec arrows parameters expression =
    match Types.get_desc expression with
    | Types.Tarrow (Asttypes.Nolabel, parameter, result, _) ->
        let parameter = with_identity cmi parameter labels in
        arrows (parameter :: parameters) result
    | Types.Tarrow _ -> fail "labelled/optional function arrows are unsupported"
    | _ ->
        if parameters = [] then fail "CMI type does not prove a function";
        (List.rev parameters, with_identity cmi expression labels)
  in
  arrows [] expression

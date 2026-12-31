open Ast

type pending_function = {
  reserved_function_type : type_index;
  locals : (string option * value_type) list;
  label : string option;
  mutable body : instr list option;
}

type t = {
  mutable types_rev : type_group list;
  mutable type_count : int;
  mutable imports_rev : import list;
  mutable functions_rev : pending_function list;
  function_by_index : (int, pending_function) Hashtbl.t;
  mutable tables_rev : table list;
  mutable globals_rev : global list;
  mutable tags_rev : tag list;
  mutable exports_rev : export list;
  mutable imported_functions : int;
  mutable imported_tables : int;
  mutable imported_globals : int;
  mutable imported_tags : int;
}

let create () =
  {
    types_rev = [];
    type_count = 0;
    imports_rev = [];
    functions_rev = [];
    function_by_index = Hashtbl.create 17;
    tables_rev = [];
    globals_rev = [];
    tags_rev = [];
    exports_rev = [];
    imported_functions = 0;
    imported_tables = 0;
    imported_globals = 0;
    imported_tags = 0;
  }

let add_rec_group builder group =
  let first = builder.type_count in
  builder.types_rev <- Rec_type group :: builder.types_rev;
  builder.type_count <- first + List.length group;
  List.mapi (fun offset _ -> Type_index (first + offset)) group

let add_type builder subtype =
  match add_rec_group builder [ subtype ] with [ index ] -> index | _ -> assert false

let add_import builder module_name import_name import_label import_desc =
  let index =
    match import_desc with
    | Import_func _ ->
        if builder.functions_rev <> [] then
          Validate.invalidf "a function import cannot follow defined functions";
        let index = Func_index builder.imported_functions in
        builder.imported_functions <- builder.imported_functions + 1;
        Some (`Function index)
    | Import_table _ ->
        if builder.tables_rev <> [] then
          Validate.invalidf "a table import cannot follow defined tables";
        let index = Table_index builder.imported_tables in
        builder.imported_tables <- builder.imported_tables + 1;
        Some (`Table index)
    | Import_global _ ->
        if builder.globals_rev <> [] then
          Validate.invalidf "a global import cannot follow defined globals";
        let index = Global_index builder.imported_globals in
        builder.imported_globals <- builder.imported_globals + 1;
        Some (`Global index)
    | Import_tag _ ->
        if builder.tags_rev <> [] then
          Validate.invalidf "a tag import cannot follow defined tags";
        let index = Tag_index builder.imported_tags in
        builder.imported_tags <- builder.imported_tags + 1;
        Some (`Tag index)
  in
  builder.imports_rev <-
    { import_module = module_name; import_name; import_label; import_desc }
    :: builder.imports_rev;
  index

let import_function builder ~module_name ~name ?label type_index =
  match add_import builder module_name name label (Import_func type_index) with
  | Some (`Function index) -> index | _ -> assert false

let import_global builder ~module_name ~name ?label global_type =
  match add_import builder module_name name label (Import_global global_type) with
  | Some (`Global index) -> index | _ -> assert false

let import_table builder ~module_name ~name ?label table_type =
  match add_import builder module_name name label (Import_table table_type) with
  | Some (`Table index) -> index | _ -> assert false

let import_tag builder ~module_name ~name ?label type_index =
  match add_import builder module_name name label (Import_tag type_index) with
  | Some (`Tag index) -> index | _ -> assert false

let reserve_function builder ?label ?(locals = []) function_type =
  let raw_index = builder.imported_functions + List.length builder.functions_rev in
  let pending = { reserved_function_type = function_type; locals; label; body = None } in
  builder.functions_rev <- pending :: builder.functions_rev;
  Hashtbl.replace builder.function_by_index raw_index pending;
  Func_index raw_index

let define_function builder (Func_index raw_index) body =
  match Hashtbl.find_opt builder.function_by_index raw_index with
  | None -> Validate.invalidf "function %d was not reserved as a defined function" raw_index
  | Some pending ->
      if pending.body <> None then Validate.invalidf "function %d already has a body" raw_index;
      pending.body <- Some body

let add_function builder ?label ?(locals = []) function_type body =
  let index = reserve_function builder ?label ~locals function_type in
  define_function builder index body;
  index

let add_table builder ?label ?max ~min element =
  let table_type = { table_limits = { min; max }; table_element = element } in
  builder.tables_rev <- { table_type; table_label = label } :: builder.tables_rev;
  Table_index (builder.imported_tables + List.length builder.tables_rev - 1)

let add_global builder ?label ?(mutable_ = false) global_value global_init =
  let global_type = { global_value; global_mutable = mutable_ } in
  builder.globals_rev <-
    { global_type; global_init; global_label = label } :: builder.globals_rev;
  Global_index (builder.imported_globals + List.length builder.globals_rev - 1)

let add_tag builder ?label tag_type =
  builder.tags_rev <- { tag_type; tag_label = label } :: builder.tags_rev;
  Tag_index (builder.imported_tags + List.length builder.tags_rev - 1)

let export builder export_name export_desc =
  builder.exports_rev <- { export_name; export_desc } :: builder.exports_rev

let export_function builder name index = export builder name (Export_func index)
let export_global builder name index = export builder name (Export_global index)
let export_table builder name index = export builder name (Export_table index)
let export_tag builder name index = export builder name (Export_tag index)

let module_ builder =
  let functions =
    List.map
      (fun pending ->
        match pending.body with
        | None -> Validate.invalidf "a reserved function has no body"
        | Some body ->
            let { reserved_function_type = function_type; locals = function_locals; label = function_label; _ } =
              pending
            in
            { function_type; function_locals; function_body = body; function_label })
      (List.rev builder.functions_rev)
  in
  {
    types = List.rev builder.types_rev;
    imports = List.rev builder.imports_rev;
    functions;
    tables = List.rev builder.tables_rev;
    globals = List.rev builder.globals_rev;
    tags = List.rev builder.tags_rev;
    exports = List.rev builder.exports_rev;
  }

let serialize ?limits builder = Encode.serialize ?limits (module_ builder)
let serialize_exn ?limits builder = Encode.serialize_exn ?limits (module_ builder)

open Melange_compiler_libs

module Cmi_provenance = Wasm_shape.Cmi_provenance

exception Error of string

let fail message = raise (Error message)
let require condition message = if not condition then fail message
let uid = Types.Uid.of_predef_id

let max_members = 16

type representation = Constant of int | Block of int

type origin =
  | Ordinary of { owner : string; owner_crc : Digest.t; type_uid : Types.Uid.t }
  | Boolean
  | List
  | Unit

type component_layout = {
  pointer : Lambda.immediate_or_pointer;
  value_kind : Lambda.value_kind;
}

type template = {
  uid : Types.Uid.t;
  name : string;
  representation : representation;
  components : Types.type_expr list;
  component_layout : component_layout list;
}

type declaration = {
  origin : origin;
  instance : Types.type_expr;
  constructors : template list;
}

type constructor = {
  declaration : declaration;
  uid : Types.Uid.t;
  name : string;
  representation : representation;
  components : Types.type_expr list;
  component_layout : component_layout list;
}

type branch = {
  representation : representation;
  constructor : constructor;
  action : Lambda.lambda;
}

type binding = {
  identity : Ident.t;
  uid : Types.Uid.t;
  type_expr : Types.type_expr;
  value_kind : Lambda.value_kind;
  constructor : constructor;
  component : int;
}

type projection = {
  constructor : constructor;
  component : int;
  typ : Types.type_expr;
  kind : Lambda.immediate_or_pointer;
}

type t = {
  module_name : string;
  current : Cmi_format.cmi_infos;
  variants : Cmi_provenance.variants;
  local_declaration_uids : (Ident.t * Types.Uid.t) list;
  local_pattern_annotations : Melange_wasm_capture.pattern_annotation list;
  typedtree : Typedtree.structure;
}

let attempt f =
  try Ok (f ()) with
  | Error message | Cmi_provenance.Error message -> Error message

let make_template t ~uid ~name ~representation components =
  let env = t.typedtree.Typedtree.str_final_env in
  let component_layout =
    List.map (fun typ ->
        (* [Typeopt.value_kind] is not enough on its own: component access
           carries [Typeopt.maybe_pointer_type] in the pinned matcher, whereas
           construction carries a complete list of value kinds. Preserve and
           check both, using the occurrence's substituted [type_expr]. *)
        { pointer = Typeopt.maybe_pointer_type env typ;
          value_kind = Typeopt.value_kind env typ })
      components
  in
  { uid; name; representation; components; component_layout }

let rec checked_component_layout (constructor : constructor) index =
  match index, constructor.component_layout with
  | _, [] -> fail "constructor annotation exceeds its checked component count"
  | 0, layout :: _ -> layout
  | index, _ :: rest when index > 0 ->
      checked_component_layout { constructor with component_layout = rest } (index - 1)
  | _ -> fail "negative constructor component index"

let component_value_kind (constructor : constructor) index =
  attempt (fun () ->
      let component =
        if index < 0 then fail "negative constructor component index";
        match List.nth_opt constructor.components index with
        | None -> fail "constructor annotation exceeds its component count"
        | Some typ -> typ
      in
      let layout = checked_component_layout constructor index in
      require
        (match Types.get_desc component with
         | Types.Tconstr (path, [], _) when Path.same path Predef.path_int ->
             layout.pointer = Immediate && layout.value_kind = Pintval
         | _ -> true)
        "concrete int payload does not have immediate Lambda evidence";
      layout.value_kind)

let subvalue_kind = function
  | Lambda.Immediate -> Lambda.Pintval
  | Lambda.Pointer -> Lambda.Pgenval

let check_cmi_packages current dependencies =
  let cmis = current :: dependencies in
  let names = List.map (fun (cmi : Cmi_format.cmi_infos) -> cmi.Cmi_format.cmi_name) cmis in
  require
    (List.length names = List.length (List.sort_uniq String.compare names))
    "duplicate compilation-unit identities in variant CMI closure";
  require
    (match List.assoc_opt current.Cmi_format.cmi_name current.Cmi_format.cmi_crcs with
     | Some (Some _) -> true
     | Some None | None -> false)
    ("missing own CMI digest for " ^ current.Cmi_format.cmi_name)

let of_typedtree ~module_name ~local_declaration_uids ~local_pattern_annotations
    ~current ~dependencies typedtree =
  attempt (fun () ->
      check_cmi_packages current dependencies;
      require (not (String.equal module_name "")) "empty compilation-unit identity";
      { module_name;
        current;
        variants = Cmi_provenance.variants_of_cmis (current :: dependencies);
        local_declaration_uids;
        local_pattern_annotations;
        typedtree })

let of_capture ~current ~dependencies capture =
  match capture.Melange_wasm_capture.module_name, capture.typedtree with
  | Known module_name, Some typedtree ->
      attempt (fun () ->
          require (String.equal current.Cmi_format.cmi_name module_name)
            "Wasm capture and current CMI have different compilation-unit identities";
          match
            of_typedtree ~module_name
              ~local_declaration_uids:capture.local_declaration_uids
              ~local_pattern_annotations:capture.local_pattern_annotations
              ~current ~dependencies typedtree
          with
          | Ok contract -> contract
          | Error message -> fail message)
  | Unknown { reason }, _ | Error { message = reason }, _ -> Error reason
  | Known _, None -> Error "missing Typedtree provenance for variant contract"

let origin (declaration : declaration) = declaration.origin
let declaration_type (declaration : declaration) = declaration.instance
let constructor_of_template declaration (template : template) =
  { declaration; uid = template.uid; name = template.name;
    representation = template.representation; components = template.components;
    component_layout = template.component_layout }
let constructors (declaration : declaration) =
  List.map (constructor_of_template declaration) declaration.constructors
let component_count (constructor : constructor) = List.length constructor.components
let component_types (constructor : constructor) = constructor.components
let constructor_uid (constructor : constructor) = constructor.uid
let constructor_name (constructor : constructor) = constructor.name
let constructor_representation (constructor : constructor) = constructor.representation
let source_type (binding : binding) = binding.type_expr
let source_value_kind (binding : binding) = binding.value_kind
let binder_identity (binding : binding) = binding.identity
let binder_uid (binding : binding) = binding.uid
let binding_constructor (binding : binding) = binding.constructor
let binding_component (binding : binding) = binding.component
let branch_tag (branch : branch) = branch.representation
let branch_constructor (branch : branch) = branch.constructor
let branch_action (branch : branch) = branch.action

let check_owner_crc t declaration =
  let owner = declaration.Cmi_provenance.owner in
  if not (String.equal owner t.module_name) then
    match List.assoc_opt owner t.current.Cmi_format.cmi_crcs with
    | Some (Some digest) ->
        require (Digest.equal digest declaration.Cmi_provenance.owner_crc)
          ("requester/provider CMI CRC mismatch for " ^ owner)
    | None -> fail ("no checked requester CRC for variant provider " ^ owner)
    | Some None -> fail ("requester has no checked digest for variant provider " ^ owner)

let substitute_parameters parameters arguments components =
  require
    (List.compare_lengths parameters arguments = 0)
    "ordinary-variant type parameter/instance arity mismatch";
  components
  |> List.map (fun component ->
      let substituted =
        try
          Ctype.apply Env.empty parameters component arguments
        with
        | Ctype.Cannot_apply ->
            fail "CMI ordinary-variant component substitution failed"
        | Not_found ->
            fail "ordinary-variant component substitution has an unresolved identity"
      in
      (* The raw description/declaration variables must be substituted before
         they are instantiated. Instantiating first loses the shared parameter
         identities, while substitution without instantiation retains stale
         declaration variables in component kind/type evidence. *)
      Ctype.instance substituted)

let substitute provenance arguments components =
  substitute_parameters provenance.Cmi_provenance.declaration.Types.type_params
    arguments components

let same_types t ~generic expected actual =
  List.compare_lengths expected actual = 0
  && Ctype.is_equal t.typedtree.Typedtree.str_final_env generic expected actual

let ordinary_declaration t provenance instance arguments =
  let declaration = provenance.Cmi_provenance.declaration in
  check_owner_crc t provenance;
  require (declaration.Types.type_private = Asttypes.Public)
    "private variant declaration is outside the ordinary-variant pilot";
  require (declaration.Types.type_arity = List.length declaration.type_params)
    "ordinary-variant declaration arity disagrees with its parameters";
  let constructors =
    match declaration.type_kind with
    | Types.Type_variant (constructors, Types.Variant_regular) -> constructors
    | Types.Type_variant (_, Types.Variant_unboxed) ->
        fail "unboxed variant is not an ordinary boxed/immediate variant"
    | Types.Type_abstract _ | Types.Type_record _ | Types.Type_open
    | Types.Type_external _ -> fail "variant candidate is not a variant declaration"
  in
  require (List.length constructors <= max_members)
    "ordinary-variant constructor bound exceeded";
  let constants, blocks =
    List.partition (fun (constructor : Types.constructor_declaration) ->
        match constructor.cd_args with Types.Cstr_tuple [] -> true | _ -> false)
      constructors
  in
  let find_position constructor constructors =
    match List.filter (fun (_, candidate) ->
        Types.Uid.equal constructor.Types.cd_uid
          (candidate : Types.constructor_declaration).cd_uid)
        (List.mapi (fun index candidate -> index, candidate) constructors)
    with
    | [position, _] -> position
    | [] -> fail "constructor UID is missing from its physical partition"
    | _ -> fail "duplicate constructor UID in ordinary-variant declaration"
  in
  let templates =
    List.map (fun (constructor : Types.constructor_declaration) ->
        require (constructor.cd_res = None)
          "GADT/existential constructor result is outside the ordinary-variant pilot";
        let components =
          match constructor.cd_args with
          | Types.Cstr_tuple components -> components
          | Types.Cstr_record _ ->
              fail "inline-record constructor requires a distinct typed contract"
        in
        let components = substitute provenance arguments components in
        let representation =
          match components with
          | [] -> Constant (find_position constructor constants)
          | _ -> Block (find_position constructor blocks)
        in
        make_template t ~uid:constructor.cd_uid ~name:(Ident.name constructor.cd_id)
          ~representation components)
      constructors
  in
  ignore
    (List.fold_left (fun predecessors (template : template) ->
         require
           (not (List.exists (fun (predecessor : template) ->
                Types.Uid.equal predecessor.uid template.uid) predecessors))
           "duplicate ordinary-variant constructor UID";
         template :: predecessors)
       [] templates);
  { origin = Ordinary { owner = provenance.owner;
                        owner_crc = provenance.owner_crc;
                        type_uid = provenance.uid };
    instance;
    constructors = templates }

let intrinsic_declaration t path arguments instance =
  if Path.same path Predef.path_unit then (
    require (arguments = []) "unit constructor has unexpected type arguments";
    { origin = Unit;
      instance;
      constructors =
        [make_template t ~uid:(uid Predef.ident_void) ~name:"()"
           ~representation:(Constant 0) []] })
  else if Path.same path Predef.path_bool then (
    require (arguments = []) "boolean constructor has unexpected type arguments";
    { origin = Boolean;
      instance;
      constructors =
        [make_template t ~uid:(uid Predef.ident_false) ~name:"false"
           ~representation:(Constant 0) [];
         make_template t ~uid:(uid Predef.ident_true) ~name:"true"
           ~representation:(Constant 1) []] })
  else (
    require (Path.same path Predef.path_list && List.length arguments = 1)
      "unsupported intrinsic variant declaration";
    let element = List.hd arguments in
    { origin = List;
      instance;
      constructors =
        [make_template t ~uid:(uid Predef.ident_nil) ~name:"[]"
           ~representation:(Constant 0) [];
         make_template t ~uid:(uid Predef.ident_cons) ~name:"::"
           ~representation:(Block 0) [element; instance]] })

let rec declaration_of_path t ~owner ~instance path =
  attempt (fun () ->
      match Types.get_desc instance with
      | Types.Tconstr (actual_path, arguments, _) when Path.same path actual_path ->
          let declaration =
            if Path.same path Predef.path_bool || Path.same path Predef.path_list
               || Path.same path Predef.path_unit then
              intrinsic_declaration t actual_path arguments instance
            else
              match
                Cmi_provenance.variant_of_path ~owner ~variants:t.variants
                  ~local_annotations:(t.module_name, t.local_declaration_uids) actual_path
              with
              | Some provenance -> ordinary_declaration t provenance instance arguments
              | None -> fail "missing or ambiguous owner/UID ordinary-variant declaration"
          in
          declaration
      | Types.Tsubst (body, _) ->
          (match declaration_of_path t ~owner ~instance:body path with
          | Ok declaration -> declaration
          | Error message -> fail message)
      | Types.Tvar _ | Types.Tlink _ | Types.Tpoly _ | Types.Tunivar _
      | Types.Tarrow _ | Types.Ttuple _ | Types.Tobject _ | Types.Tfield _
      | Types.Tnil | Types.Tvariant _ | Types.Tpackage _ | Types.Tfunctor _
      | Types.Texpand _ ->
          fail "variant contract requires a concrete monomorphic constructor type"
      | Types.Tconstr _ ->
          fail "ordinary-variant path and instance type disagree")

let rec declaration_of_type t ~owner typ =
  match Types.get_desc typ with
  | Types.Tconstr (path, _, _) -> declaration_of_path t ~owner ~instance:typ path
  | Types.Tsubst (body, _) -> declaration_of_type t ~owner body
  | Types.Tvar _ | Types.Tlink _ | Types.Tpoly _ | Types.Tunivar _
  | Types.Tarrow _ | Types.Ttuple _ | Types.Tobject _ | Types.Tfield _
  | Types.Tnil | Types.Tvariant _ | Types.Tpackage _ | Types.Tfunctor _
  | Types.Texpand _ ->
      Error "variant contract requires a concrete monomorphic constructor type"

let unique_representation (declaration : declaration) representation =
  match
    List.filter (fun (constructor : constructor) -> constructor.representation = representation)
      (constructors declaration)
  with
  | [constructor] -> constructor
  | [] ->
      fail (Printf.sprintf "variant has no constructor at constant/tag %d"
              (match representation with Constant index | Block index -> index))
  | _ :: _ :: _ -> fail "multiple constructors share a checked physical partition slot"

let projection (constructor : constructor) index =
  attempt (fun () ->
      match constructor.representation with
      | Constant _ -> fail "constant constructor has no payload projection"
      | Block _ ->
          if index >= 0 then
            match List.nth_opt constructor.components index with
            | Some typ -> typ
            | None -> fail "constructor projection exceeds CMI component count"
          else fail "negative constructor projection")

let count (declaration : declaration) predicate =
  List.fold_left (fun count (template : template) -> if predicate template then count + 1 else count)
    0 declaration.constructors

let constant_count (declaration : declaration) = count declaration (function
    | ({ representation = Constant _; _ } : template) -> true
    | { representation = Block _; _ } -> false)

let block_count (declaration : declaration) = count declaration (function
    | ({ representation = Block _; _ } : template) -> true
    | { representation = Constant _; _ } -> false)

let constant t ~owner ~typ ~ordinal ~info =
  attempt (fun () ->
      let declaration =
        match declaration_of_type t ~owner typ with
        | Ok declaration -> declaration
        | Error message -> fail message
      in
      require (ordinal >= 0) "negative constant constructor ordinal";
      let constructor = unique_representation declaration (Constant ordinal) in
      (match declaration.origin, info with
       | Ordinary _, Lambda.Pt_constructor { name; const; non_const; _ }
       | List, Lambda.Pt_constructor { name; const; non_const; _ }
       | Unit, Lambda.Pt_constructor { name; const; non_const; _ } ->
           require (String.equal name constructor.name)
             "constant constructor debug name disagrees with resolved UID";
           require (const = constant_count declaration && non_const = block_count declaration)
             "constant constructor partition counts disagree with CMI declaration"
       | Boolean, Lambda.Pt_builtin_boolean ->
           require (ordinal = 0 || ordinal = 1)
             "boolean has an unknown constant ordinal"
       | Ordinary _, _ | List, _ | Unit, _ ->
           fail "constant ordinary/list/unit constructor lacks Pt_constructor evidence"
       | Boolean, _ -> fail "boolean constant lacks Pt_builtin_boolean evidence");
      (* Preserve CMI-instantiated fields. A raw constructor description may
         still carry its declaration's type variables even when its result path
         is a fully concrete instance. *)
      constructor)

let check_block_metadata (declaration : declaration) (constructor : constructor)
    num_nonconst name field_count =
  require (String.equal constructor.name name)
    "block constructor debug name disagrees with resolved UID";
  require (num_nonconst = block_count declaration)
    "block constructor nonconstant partition disagrees with CMI declaration";
  require (field_count = component_count constructor)
    "constructor block width disagrees with CMI tuple components"

let ordinary_block ~tag ~name ~num_nonconst ~field_count ~shape declaration =
  require (tag >= 0) "negative ordinary-variant block tag";
  let constructor = unique_representation declaration (Block tag) in
  check_block_metadata declaration constructor num_nonconst name field_count;
  require
    (Some shape = Some (List.map (fun (layout : component_layout) -> layout.value_kind)
                          constructor.component_layout))
    "ordinary-variant constructor shape disagrees with its component types";
  constructor

let block t ~owner ~typ primitive ~field_count =
  attempt (fun () ->
      let declaration =
        match declaration_of_type t ~owner typ with
        | Ok declaration -> declaration
        | Error message -> fail message
      in
      match primitive with
      | Lambda.Pmakeblock
          (tag, Blk_constructor { name; num_nonconst; _ }, Asttypes.Immutable, shape) ->
          let shape = match shape with
            | Some shape -> shape
            | None -> fail "ordinary dynamic constructor has no component shape"
          in
          (match declaration.origin with
           | Ordinary _ | List ->
               ordinary_block ~tag ~name ~num_nonconst ~field_count ~shape declaration
           | Boolean | Unit -> fail "boolean/unit cannot use a payload-block constructor")
      | Lambda.Pmakeblock (_, _, Asttypes.Mutable, _) ->
          fail "mutable block is not an immutable ordinary-variant constructor"
      | Lambda.Pmakeblock _ ->
          fail "non-constructor block metadata is not ordinary-variant evidence"
      | _ -> fail "ordinary-variant construction requires the complete Pmakeblock primitive")

let constant_block t ~owner ~typ ~tag ~info ~field_count =
  attempt (fun () ->
      let declaration =
        match declaration_of_type t ~owner typ with
        | Ok declaration -> declaration
        | Error message -> fail message
      in
      match info with
      | Lambda.Blk_constructor { name; num_nonconst; _ } ->
          (match declaration.origin with
           | Ordinary _ | List ->
               require (tag >= 0) "negative ordinary-variant block tag";
               let constructor = unique_representation declaration (Block tag) in
               check_block_metadata declaration constructor num_nonconst name field_count;
               constructor
           | Boolean | Unit -> fail "boolean/unit cannot use a constant payload block")
      | Lambda.Blk_tuple | Lambda.Blk_array | Lambda.Blk_poly_var _
      | Lambda.Blk_record _ | Lambda.Blk_module _ | Lambda.Blk_module_export _
      | Lambda.Blk_extension_slot | Lambda.Blk_extension _ | Lambda.Blk_na _
      | Lambda.Blk_some | Lambda.Blk_some_not_nested | Lambda.Blk_record_inlined _
      | Lambda.Blk_record_ext _ | Lambda.Blk_class ->
          fail "constant block has a non-variant compiled representation")

let checked_names (declaration : declaration) = function
  | None -> ()
  | Some (names : Lambda.switch_names) ->
      require (Array.length names.consts = constant_count declaration
               && Array.length names.blocks = block_count declaration)
        "Lambda switch-name partition disagrees with CMI declaration";
      List.iter (fun (constructor : constructor) ->
          match constructor.representation with
          | Constant ordinal when ordinal < Array.length names.consts ->
              require (String.equal names.consts.(ordinal).name constructor.name)
                "Lambda constant switch-name disagrees with resolved declaration"
          | Block tag when tag < Array.length names.blocks ->
              let block = names.blocks.(tag) in
              require (String.equal block.cstr_name.name constructor.name)
                "Lambda block switch-name disagrees with resolved declaration"
          | Constant _ | Block _ -> require false "switch-name index exceeds CMI partition")
        (constructors declaration)

let branches (declaration : declaration) kind cases =
  let checked =
    List.map (fun (index, action) ->
        require (index >= 0) "negative Lambda switch ordinal";
        let representation =
          match kind with `Constant -> Constant index | `Block -> Block index
        in
        { representation;
          constructor = unique_representation declaration representation;
          action })
      cases
  in
  require
    (List.length checked = List.length (List.sort_uniq compare
        (List.map (fun (branch : branch) -> branch.representation) checked)))
    "duplicate Lambda switch constructor tag";
  checked

let switch t ~owner ~scrutinee_type sw =
  attempt (fun () ->
      let declaration =
        match declaration_of_type t ~owner scrutinee_type with
        | Ok declaration -> declaration
        | Error message -> fail message
      in
      require (declaration.constructors <> [])
        "empty variant has no supported ordinary constructor discrimination";
      require (sw.Lambda.sw_numconsts = constant_count declaration
               && sw.sw_numblocks = block_count declaration)
        "Lambda switch partitions disagree with CMI declaration";
      checked_names declaration sw.sw_names;
      let constants = branches declaration `Constant sw.sw_consts in
      let blocks = branches declaration `Block sw.sw_blocks in
      (constants, blocks, sw.sw_failaction))

let list_if t ~owner ~scrutinee_type ~scrutinee expression =
  attempt (fun () ->
      let declaration =
        match declaration_of_type t ~owner scrutinee_type with
        | Ok ({ origin = List; _ } as declaration) -> declaration
        | Ok { origin = Ordinary _ | Boolean | Unit; _ } ->
            fail "list_if requires the exact predefined list type"
        | Error message -> fail message
      in
      let nonempty, empty =
        match expression with
        | Lambda.Lifthenelse (Lvar identity, nonempty, empty) ->
            require (Ident.same identity scrutinee)
              "list conditional uses a different Lambda scrutinee";
            nonempty, empty
        | _ -> fail "not a whole list conditional on the expected Lvar scrutinee"
      in
      let nil = unique_representation declaration (Constant 0) in
      let cons = unique_representation declaration (Block 0) in
      ({ representation = Constant 0; constructor = nil; action = empty },
       { representation = Block 0; constructor = cons; action = nonempty }))

let same_representation expected actual =
  match expected, actual with
  | Data_types.Cstr_constant expected, Constant actual
  | Data_types.Cstr_block expected, Block actual -> expected = actual
  | Data_types.Cstr_constant _, Block _ | Data_types.Cstr_block _, Constant _
  | Data_types.Cstr_unboxed, _ | Data_types.Cstr_extension _, _ -> false

let source_constructor t ~instance description =
  attempt (fun () ->
      require (not description.Data_types.cstr_generalized)
        "generalized constructor is outside the ordinary-variant pilot";
      require (description.cstr_existentials = [])
        "existential constructor is outside the ordinary-variant pilot";
      let declaration, constructor =
        match Types.get_desc instance with
        | Types.Tconstr (path, arguments, _)
          when Path.same path Predef.path_bool || Path.same path Predef.path_list
               || Path.same path Predef.path_unit ->
            let declaration = intrinsic_declaration t path arguments instance in
            let constructor =
              match List.filter (fun (template : template) ->
                  Types.Uid.equal template.uid description.cstr_uid)
                  declaration.constructors
              with
              | [template] ->
                  { declaration; uid = template.uid; name = template.name;
                    representation = template.representation;
                    components = description.Data_types.cstr_args;
                    component_layout = template.component_layout }
              | [] -> fail "missing predefined constructor UID"
              | _ -> fail "ambiguous predefined constructor UID"
            in
            declaration, constructor
        | Types.Tconstr _ ->
            let result_path =
              match Types.get_desc instance with
              | Types.Tconstr (path, _, _) -> path
              | _ -> assert false
            in
            (match Types.get_desc description.Data_types.cstr_res with
             | Types.Tconstr (path, _, _) when Path.same path result_path -> ()
             | Types.Tconstr _ ->
                 fail "source constructor result and occurrence paths disagree"
             | _ -> fail "source constructor result is not a concrete path");
            let candidate =
              match Cmi_provenance.constructors_of_uid t.variants description.cstr_uid with
              | [candidate] -> candidate
              | [] -> fail "missing CMI declaration for exact source constructor UID"
              | _ -> fail "multiple CMI declarations for one source constructor UID"
            in
            let provenance, cmi_constructor = candidate in
            let selected =
              match
                Cmi_provenance.variant_of_path ~owner:t.module_name
                  ~variants:t.variants
                  ~local_annotations:(t.module_name, t.local_declaration_uids)
                  result_path
              with
              | Some selected -> selected
              | None -> fail "source constructor occurrence has no checked CMI path"
            in
            require
              (Types.Uid.equal selected.Cmi_provenance.uid provenance.Cmi_provenance.uid
               && String.equal selected.owner provenance.owner
               && Digest.equal selected.owner_crc provenance.owner_crc)
              "source constructor UID and occurrence path select different declarations";
            require (Types.Uid.equal cmi_constructor.Types.cd_uid description.cstr_uid)
              "ordinary-variant constructor UID mismatch";
            let arguments =
              match Types.get_desc instance with
              | Types.Tconstr (_, arguments, _) -> arguments
              | _ -> assert false
            in
            let raw_components =
              match cmi_constructor.Types.cd_args with
              | Types.Cstr_tuple components -> components
              | Types.Cstr_record _ ->
                  fail "inline-record constructor requires a distinct typed contract"
            in
            let raw_result =
              Btype.newgenty
                (Types.Tconstr
                   (result_path, provenance.Cmi_provenance.declaration.type_params,
                    ref Types.Mnil))
            in
            let source_raw = description.Data_types.cstr_res :: description.cstr_args in
            let cmi_raw = raw_result :: raw_components in
            require (same_types t ~generic:true source_raw cmi_raw)
              "raw source constructor result/components disagree with its exact CMI declaration";
            let source_parameters =
              match Types.get_desc description.Data_types.cstr_res with
              | Types.Tconstr (_, parameters, _) -> parameters
              | _ -> fail "raw source constructor result is not a concrete parameterized type"
            in
            let declaration =
              ordinary_declaration t provenance instance arguments
            in
            let constructor =
              match List.filter (fun (constructor : constructor) ->
                  Types.Uid.equal constructor.uid description.cstr_uid)
                  (constructors declaration)
              with
              | [ (constructor : constructor) ] -> constructor
              | [] -> fail "missing UID-selected ordinary constructor"
              | _ -> fail "ambiguous UID-selected ordinary constructor"
            in
            (match substitute_parameters source_parameters arguments source_raw with
             | source_result :: source_components ->
                 require (same_types t ~generic:true [source_result] [instance])
                   "substituted source constructor result disagrees with the occurrence type";
                 require (same_types t ~generic:true source_components constructor.components)
                   "substituted source constructor components disagree with the CMI occurrence"
             | [] -> fail "checked source constructor unexpectedly has no result type");
            declaration, constructor
        | _ -> fail "ordinary source constructor result is not a concrete type"
      in
      require (String.equal description.Data_types.cstr_name constructor.name)
        "source constructor name disagrees with its exact UID";
      require (description.cstr_consts = constant_count declaration
               && description.cstr_nonconsts = block_count declaration)
        "source constructor partitions disagree with CMI declaration";
      require (description.cstr_arity = List.length description.cstr_args
               && description.cstr_arity = component_count constructor)
        "source constructor argument count disagrees with CMI declaration";
      require
        (same_representation description.cstr_tag constructor.representation)
        "source constructor physical tag disagrees with its UID/CMI partition";
      (* Keep the CMI-instantiated components. Source descriptions may retain
         declaration variables even when the result path is an int instance. *)
      constructor)

let check_source t =
  attempt (fun () ->
      let constructor (description : Data_types.constructor_description) instance =
        match source_constructor t ~instance description with
        | Ok _ -> ()
        | Error message ->
            fail (Printf.sprintf "source constructor %s: %s"
                    description.Data_types.cstr_name message)
      in
      let check : type k. k Typedtree.general_pattern -> unit = fun pat ->
        match pat.pat_desc with
        | Tpat_construct (_, description, _, _) -> constructor description pat.pat_type
        | _ -> ()
      in
      let pat self node =
        check node;
        Tast_iterator.default_iterator.pat self node
      in
      let expr self (node : Typedtree.expression) =
        (match node.exp_desc with
         | Texp_construct (_, description, _) -> constructor description node.exp_type
         | _ -> ());
        Tast_iterator.default_iterator.expr self node
      in
      let iterator = { Tast_iterator.default_iterator with pat; expr } in
      iterator.structure iterator t.typedtree)

let binder t (constructor : constructor) identity =
  attempt (fun () ->
      let candidates =
        List.filter (fun (annotation : Melange_wasm_capture.pattern_annotation) ->
            Ident.same annotation.identity identity
            && Types.Uid.equal annotation.constructor constructor.uid)
          t.local_pattern_annotations
      in
      match candidates with
      | [] -> fail "no exact source Ident/constructor-UID component binder survives"
      | [annotation] ->
          ignore (checked_component_layout constructor annotation.component);
          { identity = annotation.identity;
            uid = annotation.uid;
            type_expr = annotation.typ;
            value_kind = annotation.value_kind;
            constructor;
            component = annotation.component }
      | _ -> fail "ambiguous source binder UID/type annotation")

let projected_constructor (projection : projection) = projection.constructor
let projected_component (projection : projection) = projection.component
let projected_kind (projection : projection) = projection.kind

let project_field constructor ~scrutinee ~field ~metadata expression =
  attempt (fun () ->
      let component = match projection constructor field with
        | Ok component -> component
        | Error message -> fail message
      in
      let layout = checked_component_layout constructor field in
      (match metadata, constructor.declaration.origin with
       | Lambda.Fld_variant, Ordinary _ -> ()
       | Lambda.Fld_cons, List -> ()
       | _ -> fail "field debug metadata is not the resolved constructor kind");
      (match expression with
       | Lambda.Lprim
           (Pfield (offset, kind, Immutable, expression_metadata),
            [Lvar identity], _) ->
           require (Ident.same identity scrutinee)
             "field projection uses a different Lambda scrutinee";
           require (offset = field)
             "field projection physical offset mismatch";
           require (kind = layout.pointer)
             "field projection value kind disagrees with its substituted type";
           require (expression_metadata = metadata)
             "field projection Lambda/annotation debug metadata mismatch"
       | _ -> fail "projection is not the exact immutable unary field access");
      { constructor; component = field; typ = component; kind = layout.pointer })

let let_projection t constructor ~scrutinee ~field ~metadata expression =
  attempt (fun () ->
      match expression with
      | Lambda.Llet (Alias, kind, identity, value, _) ->
          let projected =
            match project_field constructor ~scrutinee ~field ~metadata value with
            | Ok projection -> projection
            | Error message -> fail message
          in
          let binding =
            match binder t constructor identity with
            | Ok binding -> binding
            | Error message -> fail message
          in
          (* [Matching.bind_check] reaches [Lambda.bind], whose field match
             argument annotation is [Pgenval]. [Matching.bind_alias] separately
             uses [Typeopt.value_kind], but its same-identifier binding is
             eliminated by [Lambda.bind_with_value_kind]. Thus this surviving
             field-binding [kind] is deliberately independent of both the
             retained source-pattern kind and the Pfield component kind. *)
          require (kind = Lambda.Pgenval)
            "constructor-field match binding is not Lambda.bind's Pgenval alias";
          require
            (Types.eq_type binding.type_expr projected.typ
             || Ctype.is_equal t.typedtree.Typedtree.str_final_env false
                  [binding.type_expr] [projected.typ])
            "source binder type disagrees with its substituted constructor component";
          binding, projected
      | _ -> fail "not the exact source-alias projection Lambda binding")

let checked_switch t ~owner ~scrutinee_type ~scrutinee expression =
  attempt (fun () ->
      match expression with
      | Lambda.Lswitch (Lvar identity, sw, _) ->
          require (Ident.same identity scrutinee)
            "switch uses a different Lambda scrutinee";
          (match switch t ~owner ~scrutinee_type sw with
           | Ok result -> result
           | Error message -> fail message)
      | _ -> fail "not a whole Lambda switch on the expected Lvar scrutinee")

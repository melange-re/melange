open Melange_compiler_libs

type value = { shape : shape; stages : int list option }

and shape =
  | Unknown
  | Non_function
  | Variable of int
  | Arrow of shape * shape
  | Tuple of shape list
  | List of shape
  | Array of shape list
  | Record of (string * shape) list

type type_description = {
  parameters : string list;
  language_parameters : string list;
  result : string;
  representation : string;
  residuals : string list;
  shape : shape;
}

type unit_cmi = {
  cmi : Cmi_format.cmi_infos;
  values : (string * type_description) list;
}

type substitution = (int * shape) list ref

type t = {
  current : unit_cmi;
  dependencies : (string * unit_cmi) list;
  local_types : (Ident.t * shape) list;
  records : (string * (Types.type_expr list * (string * Types.type_expr) list)) list;
  shapes : (Ident.t * value) list ref;
  mutable applications : (Lambda.lambda_apply * value) list;
  substitutions : substitution;
  next_variable : int ref;
}

exception Error of string

let error message = raise (Error message)
let invalid message = raise (Invalid_argument message)
let max_arity = 16

let canonical cmi ty =
  try Cmi_type.render cmi ty with Cmi_type.Error message -> error message

let language cmi ty =
  try Cmi_type.language cmi ty with Cmi_type.Error message -> error message

let arrow_count ({ shape; _ } : value) =
  let rec visit count shape =
    match shape with Arrow (_, result) -> visit (succ count) result | _ -> count
  in
  visit 0 shape

let shape_of_type records variables ty =
  let rec from_type variables ty =
    match Types.get_desc ty with
    | Types.Tarrow (label, parameter, result, _) ->
        if label <> Asttypes.Nolabel then invalid "optional or labelled arrow";
        Arrow (from_type variables parameter, from_type variables result)
    | Types.Tvar _ -> (
        match List.assoc_opt (Types.get_id ty) variables with
        | Some replacement -> replacement
        | None -> Variable (Types.get_id ty))
    | Types.Ttuple elements -> Tuple (List.map (fun (_, element) -> from_type variables element) elements)
    | Types.Tconstr (path, [], _) when Path.same path Predef.path_int ->
        Non_function
    | Types.Tconstr (path, [], _)
      when Path.same path Predef.path_bool
           || Path.same path Predef.path_char
           || Path.same path Predef.path_exn
           || Path.same path Predef.path_string
           || Path.same path Predef.path_bytes
           || Path.same path Predef.path_unit ->
        (* These built-in representations are not functions, including the
           fixed exception block.  Function payloads inside an exception do
           not turn the exception value itself into callable provenance. *)
        Non_function
    | Types.Tconstr (path, [argument], _) when Path.same path Predef.path_list ->
        List (from_type variables argument)
    | Types.Tconstr (path, [argument], _) when Path.same path Predef.path_array ->
        Array [from_type variables argument]
    | Types.Tconstr (path, [argument], _)
      when String.equal (Path.name path) "ref" || String.equal (Path.name path) "Stdlib.ref" ->
        (* The standard ref has one physical [contents] field.  Recover that
           concrete non-callable shape so legitimate imported refs do not get
           confused with an unknown raw block. *)
        Record [("contents", from_type variables argument)]
    | Types.Tconstr (path, arguments, _) -> (
        match List.assoc_opt (Path.name path) records with
        | None -> Unknown
        | Some (parameters, fields) when List.compare_lengths parameters arguments = 0 ->
            let variables =
              List.map2 (fun parameter argument -> (Types.get_id parameter, from_type variables argument)) parameters arguments
              @ variables
            in
            Record (List.map (fun (name, field) -> (name, from_type variables field)) fields)
        | Some _ -> Unknown)
    | Types.Tpoly (body, []) -> from_type variables body
    | Types.Tsubst (expanded, _) -> from_type variables expanded
    | _ -> Unknown
  in
  from_type variables ty

let type_description records cmi ty =
  let representation = canonical cmi ty in
  let parameters, result =
    match Types.get_desc ty with
    | Types.Tarrow _ -> language cmi ty
    | _ -> [], representation
  in
  let residuals =
    let rec remaining ty =
      match Types.get_desc ty with
      | Types.Tarrow (Asttypes.Nolabel, _, result, _) ->
          canonical cmi result :: remaining result
      | Types.Tarrow _ -> invalid "optional or labelled arrow"
      | _ -> []
    in
    remaining ty
  in
  { parameters; language_parameters = parameters; result; representation; residuals;
    shape = shape_of_type !records [] ty }

let declared_labels declaration =
  match declaration.Types.type_kind with
  | Types.Type_record (labels, _) ->
      Some (List.map (fun label -> (Ident.name label.Types.ld_id, label.ld_type)) labels)
  | _ -> None

let load_cmi path =
  try Cmi_format.read_cmi path
  with Sys_error message | Invalid_argument message | Failure message ->
    error ("actual CMI is unavailable: " ^ path ^ ": " ^ message)

let scoped_digest unit_name = function
  | None | Some "" -> error ("dependency " ^ unit_name ^ " has no actual CMI CRC")
  | Some digest -> Digest.to_hex digest

let read_dependency unit_name expected =
  let basename = String.lowercase_ascii unit_name ^ ".cmi" in
  let candidates =
    List.filter_map
      (fun directory ->
        let path = Filename.concat directory basename in
        if Sys.file_exists path then Some path else None)
      (Load_path.get_path_list ())
  in
  match candidates with
  | [] -> error ("no actual CMI for dependency " ^ unit_name ^ " (" ^ basename ^ ")")
  | [ path ] ->
      let cmi = load_cmi path in
      if not (String.equal cmi.Cmi_format.cmi_name unit_name) then
        error ("CMI unit mismatch for " ^ path);
      Some (path, cmi)
  | _ -> error ("ambiguous actual CMI paths for dependency " ^ unit_name)

let load ~cmi_path ~dependencies =
  let cmi = load_cmi cmi_path in
  let units = ref [ cmi ] in
  List.iter
    (fun dependency_name ->
      let digest =
        match
          List.find_opt
            (fun (name, _) -> String.equal name dependency_name)
            cmi.Cmi_format.cmi_crcs
        with
        | Some (_, digest) -> scoped_digest dependency_name digest
        | None -> error ("no actual CMI CRC for dependency " ^ dependency_name)
      in
      let path, dependency_cmi =
        match read_dependency dependency_name digest with
        | Some pair -> pair
        | None -> error ("unreachable dependency lookup")
      in
      let actual = scoped_digest dependency_name (List.assoc_opt dependency_name dependency_cmi.Cmi_format.cmi_crcs |> Option.join) in
      if not (String.equal digest actual) then
        error
          ("CMI digest mismatch for " ^ dependency_name ^ ": expected " ^ digest
         ^ " but " ^ path ^ " has " ^ actual);
      units := dependency_cmi :: !units)
    dependencies;
  let records = ref [] in
  List.iter
    (fun cmi ->
      List.iter
        (function
          | Types.Sig_type (id, declaration, _, _) -> (
              match declared_labels declaration with
              | None -> ()
              | Some labels ->
                  records := (cmi.Cmi_format.cmi_name ^ "." ^ Ident.name id,
                    (declaration.type_params, labels)) :: !records)
          | _ -> ())
        cmi.Cmi_format.cmi_sign)
    !units;
  let describe cmi =
    let values =
      List.filter_map
        (function
          | Types.Sig_value (id, declaration, _) ->
              let ty = declaration.Types.val_type in
              Some (Ident.name id, type_description records cmi ty)
          | _ -> None)
        cmi.Cmi_format.cmi_sign
    in
    { cmi; values }
  in
  let current_cmi = cmi in
  let current = describe current_cmi in
  let dependencies =
    List.filter_map
      (fun dependency ->
        if dependency == current_cmi then None
        else Some (dependency.Cmi_format.cmi_name, describe dependency))
      !units
  in
  {
    current;
    dependencies;
    local_types = [];
    records = !records;
    shapes = ref [];
    substitutions = ref [];
    applications = [];
    next_variable = ref (-1);
  }

let lookup_value_description unit name =
  match List.assoc_opt name unit.values with
  | Some description -> description
  | None -> error ("missing CMI value declaration for " ^ unit.cmi.cmi_name ^ "." ^ name)

let lookup_description unit name =
  try lookup_value_description unit name
  with Error message ->
    let non_value =
      List.find_map
        (function
          | Types.Sig_module (id, Types.Mp_present, { Types.md_type = Types.Mty_alias path; _ }, _, _)
            when String.equal (Ident.name id) name -> Some (Cmi_type.module_alias unit.cmi path)
          | Types.Sig_module (id, _, _, _, _) when String.equal (Ident.name id) name ->
              let digest = scoped_digest unit.cmi.cmi_name (List.assoc_opt unit.cmi.cmi_name unit.cmi.cmi_crcs |> Option.join) in
              Some (Printf.sprintf "module-structure:cmi:%s.%s@%s;alias-relationship=unknown"
                unit.cmi.cmi_name name digest)
          | Types.Sig_typext (id, extension, _, _) when String.equal (Ident.name id) name ->
              if extension.ext_ret_type <> None then error "GADT exception return type is unsupported";
              let arguments = match extension.ext_args with
                | Types.Cstr_tuple types -> List.map (Cmi_type.canonical unit.cmi) types
                | Types.Cstr_record _ -> error "record exception payload requires an explicit record ABI"
              in
              let digest = scoped_digest unit.cmi.cmi_name (List.assoc_opt unit.cmi.cmi_name unit.cmi.cmi_crcs |> Option.join) in
              Some (Printf.sprintf "exception:cmi:%s.%s@%s(%s)" unit.cmi.cmi_name name digest (String.concat "," arguments))
          | Types.Sig_value _ | Types.Sig_type _ | Types.Sig_modtype _ | Types.Sig_class _
          | Types.Sig_class_type _ | Types.Sig_typext _ | Types.Sig_module _ -> None)
        unit.cmi.cmi_sign
    in
    match non_value with
    | Some representation ->
        { parameters = []; language_parameters = []; result = representation; representation; residuals = [];
          shape = Unknown }
    | None -> error message

let value t id = List.find_opt (fun (other, _) -> Ident.same id other) !(t.shapes) |> Option.map snd

let local_type t id fallback =
  match List.find_opt (fun (other, _) -> Ident.same id other) t.local_types with
  | Some (_, shape) -> shape
  | None -> fallback

let rec deref substitutions shape =
  match shape with
  | Variable id -> (
      match List.assoc_opt id !substitutions with
      | Some replacement -> deref substitutions replacement
      | None -> shape)
  | _ -> shape

let rec occurs id shape =
  match deref (ref []) shape with
  | Variable other -> Int.equal id other
  | Non_function -> false
  | Arrow (parameter, result) -> occurs id parameter || occurs id result
  | Tuple elements -> List.exists (occurs id) elements
  | List element -> occurs id element
  | Array elements -> List.exists (occurs id) elements
  | Record fields -> List.exists (fun (_, field) -> occurs id field) fields
  | Unknown -> false

let rec unify substitutions left right =
  match (deref substitutions left, deref substitutions right) with
  | Unknown, _ | _, Unknown -> ()
  | Variable id, shape when not (occurs id shape) ->
      if not (List.mem_assoc id !substitutions) then substitutions := (id, shape) :: !substitutions
  | Arrow (lp, lr), Arrow (rp, rr) ->
      unify substitutions lp rp;
      unify substitutions lr rr
  | Tuple left, Tuple right when List.compare_lengths left right = 0 ->
      List.iter2 (unify substitutions) left right
  | List left, List right -> unify substitutions left right
  | Array left, Array right -> (
      match left, right with
      | [left], right -> List.iter (unify substitutions left) right
      | left, [right] -> List.iter (unify substitutions right) left
      | left, right when List.compare_lengths left right = 0 -> List.iter2 (unify substitutions) left right
      | _ -> ())
  | Record left, Record right when List.compare_lengths left right = 0 ->
      List.iter2
        (fun (left_name, field) (right_name, other) ->
          if String.equal left_name right_name then unify substitutions field other)
        left right
  | _ -> ()

let unknown_value = { shape = Unknown; stages = None }

let fresh_variable t =
  let id = !(t.next_variable) in
  decr t.next_variable;
  id

let cmi_value (description : type_description) = { shape = description.shape; stages = None }

let rec split_arrows count shape =
  if count = 0 then ([], Some shape)
  else
    match shape with
    | Arrow (parameter, result) ->
        let parameters, rest = split_arrows (pred count) result in
        (parameter :: parameters, rest)
    | _ -> ([], None)

let function_value parameters body_shape body_stages =
  let arity = List.length parameters in
  if arity = 0 then
    { shape = body_shape; stages = Some (0 :: Option.value body_stages ~default:[]) }
  else
    { shape = List.fold_right (fun parameter result -> Arrow (parameter, result)) parameters body_shape;
      stages = Some (arity :: Option.value body_stages ~default:[]) }

let expected_function expected parameters body body_stages =
  let arity = List.length parameters in
  match expected with
  | None -> function_value parameters body body_stages
  | Some expected_value -> (
      if arity = 0 then
        { expected_value with stages = Some (0 :: Option.value body_stages ~default:[]) }
      else
        match split_arrows arity expected_value.shape with
        | parameters, Some _ when List.length parameters = arity ->
            { expected_value with stages = Some (arity :: Option.value body_stages ~default:[]) }
        | _ -> error "source function arity disagrees with actual CMI type")

let rec does_not_return expression =
  match expression with
  | Lambda.Lstaticraise _ | Lambda.Lprim (Lambda.Praise _, _, _) -> true
  | Lambda.Lsequence (_, body) -> does_not_return body
  | Lambda.Llet (_, _, _, _, body) | Lambda.Lmutlet (_, _, _, body) -> does_not_return body
  | Lambda.Lifused (_, body) -> does_not_return body
  | Lambda.Lifthenelse (_, ifso, ifnot) -> does_not_return ifso && does_not_return ifnot
  | Lambda.Lstaticcatch (body, _, handler) | Lambda.Ltrywith (body, _, handler) ->
      does_not_return body && does_not_return handler
  | _ -> false

let rec shape_has_callable t shape =
  match deref t.substitutions shape with
  | Arrow _ -> true
  | Tuple fields -> List.exists (shape_has_callable t) fields
  | List element -> shape_has_callable t element
  | Array elements -> List.exists (shape_has_callable t) elements
  | Record fields -> List.exists (fun (_, field) -> shape_has_callable t field) fields
  | Unknown | Non_function | Variable _ -> false

(* Array writes are also the runtime representation of [Obj.set_field] and
   unsafe raw/computed aliases.  Unknown is not proof of Non_function: only a
   constructor/CMI array whose every known element is non-callable is a trusted
   mutable target.  Ordinary typed ref/record [Psetfield] keeps its existing
   check and does not use this raw-alias rule. *)
let rec mutation_shape_unsafe t shape =
  match deref t.substitutions shape with
  | Unknown | Variable _ | Arrow _ -> true
  | Tuple fields -> List.exists (mutation_shape_unsafe t) fields
  | List element -> mutation_shape_unsafe t element
  | Array elements -> List.exists (mutation_shape_unsafe t) elements
  | Record fields -> List.exists (fun (_, field) -> mutation_shape_unsafe t field) fields
  | Non_function -> false

let rec require_compatible t diagnostic expected actual =
  let expected = deref t.substitutions expected in
  let actual = deref t.substitutions actual in
  match expected, actual with
  | Unknown, _ | _, _ when not (shape_has_callable t expected) -> ()
  | Arrow (expected_parameter, expected_result), Arrow (actual_parameter, actual_result) ->
      require_compatible t diagnostic expected_parameter actual_parameter;
      require_compatible t diagnostic expected_result actual_result
  | Tuple expected_fields, Tuple actual_fields
    when List.compare_lengths expected_fields actual_fields = 0 ->
      List.iter2 (require_compatible t diagnostic) expected_fields actual_fields
  | List expected_element, List actual_element ->
      require_compatible t diagnostic expected_element actual_element
  | Array expected_elements, Array actual_elements -> (
      match expected_elements, actual_elements with
      | [expected_element], actual_elements ->
          List.iter (require_compatible t diagnostic expected_element) actual_elements
      | expected_elements, actual_elements when List.compare_lengths expected_elements actual_elements = 0 ->
          List.iter2 (require_compatible t diagnostic) expected_elements actual_elements
      | _ -> error diagnostic)
  | Record expected_fields, Record actual_fields
    when List.compare_lengths expected_fields actual_fields = 0 ->
      (* Record names are matched at their physical ordinals.  Looking up a
         matching name elsewhere would validate a different closure layout
         than the one actually projected at runtime. *)
      List.iter2
        (fun (expected_name, expected_field) (actual_name, actual_field) ->
          if not (String.equal expected_name actual_name) then error diagnostic;
          require_compatible t diagnostic expected_field actual_field)
        expected_fields actual_fields
  | _ -> error diagnostic

(* A concrete annotation is not evidence that an unsafe cast changed the
   runtime value.  Preserve source provenance wherever the source contains a
   callable or an unresolved shape; recurse through compatible containers so
   this also holds inside otherwise non-callable records and arrays.  Known
   non-callable CMI shapes still describe ordinary projected/imported data. *)
let rec retain_provenance t expected actual =
  let expected = deref t.substitutions expected in
  let actual = deref t.substitutions actual in
  match expected, actual with
  | Unknown, _ -> actual
  | _, Unknown -> if shape_has_callable t expected then expected else actual
  | Variable _, _ -> actual
  | _, Variable _ -> if shape_has_callable t expected then expected else actual
  | Arrow (expected_parameter, expected_result), Arrow (actual_parameter, actual_result) ->
      Arrow
        ( retain_provenance t expected_parameter actual_parameter,
          retain_provenance t expected_result actual_result )
  | Tuple expected_fields, Tuple actual_fields
    when List.compare_lengths expected_fields actual_fields = 0 ->
      Tuple (List.map2 (retain_provenance t) expected_fields actual_fields)
  | List expected_element, List actual_element ->
      List (retain_provenance t expected_element actual_element)
  | Array [expected_element], Array actual_elements ->
      Array (List.map (retain_provenance t expected_element) actual_elements)
  | Array expected_elements, Array [actual_element] ->
      Array (List.map (fun expected -> retain_provenance t expected actual_element) expected_elements)
  | Array expected_elements, Array actual_elements
    when List.compare_lengths expected_elements actual_elements = 0 ->
      Array (List.map2 (retain_provenance t) expected_elements actual_elements)
  | Record expected_fields, Record actual_fields
    when List.compare_lengths expected_fields actual_fields = 0
         && List.for_all2
              (fun (expected_name, _) (actual_name, _) -> String.equal expected_name actual_name)
              expected_fields actual_fields ->
      Record
        (List.map2
           (fun (name, expected_field) (_, actual_field) ->
             name, retain_provenance t expected_field actual_field)
           expected_fields actual_fields)
  | _ when mutation_shape_unsafe t actual -> actual
  | _ -> expected

(* A bare unknown alternative may contain a different physical container.
   Preserve established callable structure, but never turn a raw alternative
   into non-callable evidence merely because another branch is ordinary data.
   Compatible containers retain their nested callable and raw provenance. *)
let rec join_shapes t left right =
  let left = deref t.substitutions left in
  let right = deref t.substitutions right in
  let unresolved other =
    if shape_has_callable t other then other else Unknown
  in
  match left, right with
  | Unknown, other | Variable _, other -> unresolved other
  | other, Unknown | other, Variable _ -> unresolved other
  | Arrow (left_parameter, left_result), Arrow (right_parameter, right_result) ->
      Arrow
        ( join_shapes t left_parameter right_parameter,
          join_shapes t left_result right_result )
  | Tuple left, Tuple right when List.compare_lengths left right = 0 ->
      Tuple (List.map2 (join_shapes t) left right)
  | List left, List right -> List (join_shapes t left right)
  | Array [left], Array right -> Array (List.map (join_shapes t left) right)
  | Array left, Array [right] ->
      Array (List.map (fun element -> join_shapes t element right) left)
  | Array left, Array right when List.compare_lengths left right = 0 ->
      Array (List.map2 (join_shapes t) left right)
  | Record left, Record right
    when List.compare_lengths left right = 0
         && List.for_all2
              (fun (left_name, _) (right_name, _) -> String.equal left_name right_name)
              left right ->
      Record
        (List.map2
           (fun (name, left) (_, right) -> name, join_shapes t left right)
           left right)
  | Non_function, Non_function -> Non_function
  | _ when shape_has_callable t left -> left
  | _ when shape_has_callable t right -> right
  | _ -> Unknown

let common_stage_inclusive_join t values =
  let returning =
    List.filter_map
      (fun (branch, (value : value)) ->
        if does_not_return branch then None else (Some value : value option))
      values
  in
  let stages =
    match returning with
    | [] -> None
    | first :: rest ->
        if List.for_all (fun (value : value) -> value.stages = first.stages) rest
        then first.stages
        else None
  in
  let shape =
    match returning with
    | [] -> Unknown
    | first :: rest ->
        List.fold_left
          (fun shape (value : value) -> join_shapes t shape value.shape)
          first.shape rest
  in
  { shape; stages }

let stage_compatible_return (expected : value) (actual : value) =
  if expected.stages = actual.stages then expected.stages else None

let common_shape_if_compatible t diagnostic expected values =
  let joined = common_stage_inclusive_join t values in
  match expected with
  | Some ({ shape = Unknown | Variable _; _ } : value) -> joined
  | Some (expected_value : value) ->
      List.iter
        (fun (branch, (value : value)) ->
          if not (does_not_return branch) then
            require_compatible t diagnostic expected_value.shape value.shape)
        values;
      if joined.shape = Unknown then
        { expected_value with stages = None }
      else
        { shape = deref t.substitutions joined.shape;
          stages = stage_compatible_return expected_value joined }
  | None -> joined

let rec infer_expression t expected expression =
  match expression with
  | Lambda.Lvar id | Lmutvar id -> (
      match value t id with
      | Some found -> found
      (* Non-callable ordinary data can remain unknown. An application still
         requires its own source or actual-CMI arrow proof. *)
      | None -> unknown_value)
  | Lconst (Const_int (0, _)) -> (
      match expected with
      | Some (expected_value : value) -> (
          match deref t.substitutions expected_value.shape with
          | List _ as list_shape -> { shape = list_shape; stages = None }
          | _ -> { shape = Non_function; stages = None })
      | None -> { shape = Non_function; stages = None })
  | Lconst _ -> { shape = Non_function; stages = None }
  | Lfunction function_description -> infer_function t expected function_description
  | Llet (_, _, id, definition, body) ->
      let expected_definition = value t id in
      let definition_value = infer_expression t expected_definition definition in
      (match expected_definition with
      | None -> ()
      | Some expected_value when does_not_return definition -> ()
      | Some expected_value ->
          let diagnostic =
            match expected_value.shape with
            | Arrow _ -> (
                match deref t.substitutions definition_value.shape with
                | Non_function -> "opaque non-function source cannot establish a callable value: " ^ Ident.name id
                | _ -> "unknown or non-callable source cannot establish a callable value: " ^ Ident.name id)
            | _ -> "structured binding does not establish its callable provenance: " ^ Ident.name id
          in
          unify t.substitutions expected_value.shape definition_value.shape;
          require_compatible t diagnostic expected_value.shape definition_value.shape);
      let bound_value =
        match expected_definition with
        | None -> definition_value
        | Some expected_value -> (
            let stages =
              match definition_value.stages with
              | Some _ as stages -> stages
              | None -> expected_value.stages
            in
            let shape =
              retain_provenance t expected_value.shape definition_value.shape
            in
            { shape; stages })
      in
      bind t id bound_value;
      infer_expression t expected body
  | Lletrec (bindings, body) ->
      let placeholders =
        List.map
          (fun (binding : Lambda.rec_binding) ->
            let expected_binding = value t binding.id in
            let placeholder = infer_function_declaration t expected_binding binding.def in
            bind t binding.id placeholder;
            (binding, expected_binding))
          bindings
      in
      List.iter
        (fun ((binding : Lambda.rec_binding), expected_binding) ->
          let inferred = infer_function t expected_binding binding.def in
          bind t binding.id inferred)
        placeholders;
      infer_expression t expected body
  | Lassign (id, definition) ->
      ignore (infer_expression t None definition);
      (match value t id with
       | Some current when shape_has_callable t current.shape || current.stages <> None ->
           error "mutable callable/container rebinding is outside the typed call subset"
       | Some _ | None -> ());
      { shape = Non_function; stages = None }
  | Lapply apply -> infer_apply t apply
  | Lsequence (first, second) | Lwhile (first, second) ->
      ignore (infer_expression t None first);
      infer_expression t expected second
  | Lifused (_, body) -> infer_expression t expected body
  | Lstaticcatch (body, _, handler) -> infer_branches t expected [ body; handler ]
  | Lprim (primitive, arguments, _) -> infer_primitive t expected primitive arguments
  | Lswitch (argument, cases, _) ->
      ignore (infer_expression t None argument);
      let branches = List.map (fun (_, body) -> body) cases.sw_consts @ List.map (fun (_, body) -> body) cases.sw_blocks in
      let branches = match cases.sw_failaction with Some failure -> failure :: branches | None -> branches in
      infer_branches t expected branches
  | Lstringswitch (argument, cases, fallback, _) ->
      ignore (infer_expression t None argument);
      infer_branches t expected (List.map snd cases @ Option.to_list fallback)
  | Lstaticraise _ -> unknown_value
  | Lsend _ | Levent _ -> error "unsupported higher-order Lambda expression"
  | Ltrywith (body, _, handler) -> infer_branches t expected [ body; handler ]
  | Lifthenelse (condition, ifso, ifnot) ->
      ignore (infer_expression t None condition);
      infer_branches t expected [ ifso; ifnot ]
  | Lfor (id, start, finish, _, body) ->
      ignore (infer_expression t None start);
      ignore (infer_expression t None finish);
      bind t id { shape = Non_function; stages = None };
      ignore (infer_expression t None body);
      { shape = Non_function; stages = None }
  | Lmutlet (_, id, definition, body) ->
      let definition_value = infer_expression t None definition in
      bind t id definition_value;
      infer_expression t expected body

and infer_branches t expected branches =
  (* Every alternative is inferred before joining.  The annotation diagnostics
     retain their earlier control-flow wording; raw alternatives need not have
     identical physical containers, while callable alternatives remain strict. *)
  let values = List.map (infer_expression t expected) branches in
  let combined = List.combine branches values in
  let diagnostic = "control-flow alternatives disagree on callable provenance" in
  let joined = common_shape_if_compatible t diagnostic expected combined in
  let has_arrow = List.exists (fun value -> arrow_count value > 0) values in
  let expected_arrow =
    match expected with Some { shape = Arrow _; _ } -> true | Some _ | None -> false
  in
  if has_arrow || expected_arrow then
    List.iter2
      (fun branch (value : value) ->
        match deref t.substitutions value.shape with
        | Arrow _ -> ()
        | _ when does_not_return branch -> ()
        | _ -> error diagnostic)
      branches values;
  (* Different source implementations of one type can expose different staging.
     Preserve stage counts only when every returning alternative agrees. *)
  joined

and bind t id value = t.shapes := (id, value) :: !(t.shapes)

and infer_function_declaration t expected description =
  let arity = List.length description.Lambda.params in
  if arity > max_arity then error "source closure parameter count exceeds 16";
  match expected with
  | Some expected_value when arity = 0 -> { expected_value with stages = None }
  | Some expected_value -> (
      match split_arrows arity expected_value.shape with
      | parameters, Some _ when List.length parameters = arity -> function_value parameters Unknown None
      | _ -> error "source function arity disagrees with actual CMI type")
  | None -> function_value (List.init arity (fun _ -> Unknown)) Unknown None

and infer_function t expected description =
  let arity = List.length description.Lambda.params in
  if arity > max_arity then error "source closure parameter count exceeds 16";
  let expected_parameters, expected_body =
    match expected with
    | None ->
        (List.map
           (fun (id, _) -> local_type t id (Variable (fresh_variable t)))
           description.params, None)
    | Some expected_value when arity = 0 -> ([], Some expected_value)
    | Some expected_value -> (
        match split_arrows arity expected_value.shape with
        | parameters, Some rest when List.length parameters = arity -> (parameters, Some { shape = rest; stages = None })
        | _ -> error "source function arity disagrees with actual CMI type")
  in
  List.iter2
    (fun (id, _) parameter_shape -> bind t id { shape = parameter_shape; stages = None })
    description.params expected_parameters;
  let body = infer_expression t expected_body description.body in
  (match expected_body with
  | Some expected_result when not (does_not_return description.body) ->
      unify t.substitutions expected_result.shape body.shape;
      require_compatible t "function result does not establish its residual CMI/source arrow"
        expected_result.shape body.shape
  | Some _ | None -> ());
  expected_function expected expected_parameters body.shape body.stages
  |> fun inferred ->
  match expected with
  | None -> inferred
  | Some (expected_value : value) ->
      (* Every Lambda parameter consumes one arrow here, including a shorthand
         curried Lfunction.  A concrete result annotation is not evidence that
         Obj.magic changed the runtime value returned by the body.  Retain the
         body's provenance at the residual boundary so a returned non-callable
         alias cannot launder a callable container past its caller. *)
      let rec retain_result arity shape =
        if arity = 0 then retain_provenance t shape body.shape
        else
          match deref t.substitutions shape with
          | Arrow (parameter, result) -> Arrow (parameter, retain_result (pred arity) result)
          | _ -> shape
      in
      { inferred with shape = retain_result arity expected_value.shape }

and infer_apply t apply =
  (* A flattened apply can contain calls to several distinct closures.  The
     16-argument bound applies to each emitted call, not their combined count. *)
  let target : value = infer_expression t None apply.ap_func in
  if arrow_count target > max_arity then error "closure language arity exceeds 16";
  t.applications <- (apply, target) :: t.applications;
  let arguments : value list = List.map (infer_expression t None) apply.ap_args in
  let advance_zero (current : value) =
    match current.stages with
    | Some (0 :: rest) -> { current with stages = Some rest }
    | _ -> current
  in
  let rec consume (current : value) = function
    | [] -> advance_zero current
    | (argument_expression, (argument : value)) :: rest ->
        let current = advance_zero current in
        (match deref t.substitutions current.shape with
        | Arrow (parameter, result) ->
            unify t.substitutions parameter argument.shape;
            (* Unification may have resolved a callback variable in either
               direction. Check the argument after that substitution, including
               callable provenance in supported structured containers. *)
            if not (does_not_return argument_expression) then begin
              if shape_has_callable t argument.shape
                 && not (shape_has_callable t parameter)
              then
                error
                  "application argument erases callable provenance at a non-callable parameter boundary";
              require_compatible t "application argument has no callable provenance after substitution"
                parameter argument.shape
            end;
            let stages =
              match current.stages with
              | None -> None
              | Some [] -> None
              | Some (0 :: remaining) -> Some remaining
              | Some (arity :: remaining) when arity > 1 ->
                  Some ((arity - 1) :: remaining)
              | Some (_ :: remaining) ->
                  if remaining = [] then None else Some remaining
            in
            consume { shape = result; stages } rest
        | _ ->
            let location = Debuginfo.Scoped_location.to_location apply.ap_loc in
            error
              (Format.asprintf "application has no known remaining CMI/source arrow at %a: %a"
                 Location.print_loc location Printlambda.lambda (Lambda.Lapply apply)))
  in
  let result =
    match arguments, target.stages with
    | [], None -> error "zero-argument application lacks a source Lfunction[] stage"
    | [], _ -> advance_zero target
    | _ ->
        consume target (List.combine apply.ap_args arguments)
  in
  if arrow_count result > max_arity then error "partial application result arity exceeds 16";
  result

and infer_primitive t expected primitive arguments =
  match (primitive, arguments) with
  | Lambda.Pgetglobal global, [] -> (
      match List.assoc_opt (Ident.name global) t.dependencies with
      | None -> error ("no actual CMI for global " ^ Ident.name global)
      | Some _ -> unknown_value)
  | Pfield (index, _, _, field_info), [ Lambda.Lprim (Pgetglobal global, [], _) ] ->
      let name = Ident.name global in
      let dependency =
        match List.assoc_opt name t.dependencies with
        | Some dependency -> dependency
        | None -> error ("no actual CMI for global " ^ name)
      in
      (match nth_value dependency index with
      | field_name, description ->
          (match field_info with
          | Fld_module { name = expected_name } ->
              if not (String.equal field_name expected_name) then
                error "import field identity disagrees with actual CMI"
          | _ -> ());
          (match description with
          | Some description -> cmi_value description
          | None -> { shape = Non_function; stages = None }))
  | Pfield (_, _, _, Fld_record { name = "contents"; _ }), [ Lambda.Lvar _ | Lambda.Lmutvar _ ] ->
      (* Local ref contents are scalar storage, not callable provenance.
         Imported module fields above still retain their actual CMI. *)
      { shape = Non_function; stages = None }
  | Pfield (index, _, _, field_info), [ record ] -> (
      let record_value = infer_expression t None record in
      match (deref t.substitutions record_value.shape, field_info) with
      | Tuple fields, (Fld_tuple | Fld_na _) -> (
          (* Simplified Lambda may retain only [Fld_na] for a direct source
             projection.  Its tuple origin and index still select one exact
             CMI/source field; this is not evidence for an opaque block. *)
          match List.nth_opt fields index with
          | Some field -> { shape = field; stages = None }
          | None -> { shape = Non_function; stages = None })
      | Record fields, Fld_record { name; _ } -> (
          match List.assoc_opt name fields with
          | Some field -> { shape = field; stages = None }
          | None -> { shape = Non_function; stages = None })
      | List element, Fld_cons when index = 0 -> { shape = element; stages = None }
      | List _, Fld_cons when index = 1 -> record_value
      | _ ->
          (* A binding's expected CMI arrow is not evidence about an arbitrary
             projected word.  Only actual dependency/immutable-field evidence
             above can supply callable provenance.  In particular, a mutable
             block remains noncallable instead of reaching an invalid cast. *)
          { shape = Non_function; stages = None })
  | Pmakeblock (0, Lambda.Blk_constructor { name = "::"; _ }, Asttypes.Immutable, _), [ head; tail ] -> (
      match expected with
      | Some (expected_value : value) -> (
          match deref t.substitutions expected_value.shape with
          | List element as shape ->
              let head_value = infer_expression t (Some { shape = element; stages = None }) head in
              let tail_value = infer_expression t expected tail in
              let diagnostic = "structured list does not establish its callable provenance" in
              require_compatible t diagnostic element head_value.shape;
              require_compatible t diagnostic shape tail_value.shape;
              { shape = List head_value.shape; stages = None }
          | _ ->
              let fields = List.map (infer_expression t None) arguments in
              { shape = Tuple (List.map (fun (field : value) -> field.shape) fields); stages = None })
      | None ->
          let fields = List.map (infer_expression t None) arguments in
          { shape = Tuple (List.map (fun (field : value) -> field.shape) fields); stages = None })
  | Pmakeblock (_, Lambda.Blk_tuple, Asttypes.Immutable, _), _ ->
      let fields = List.map (infer_expression t None) arguments in
      { shape = Tuple (List.map (fun (field : value) -> field.shape) fields); stages = None }
  | Pmakeblock (_, Lambda.Blk_record names, Asttypes.Immutable, _), _ when Array.length names = List.length arguments ->
      let fields = List.map (infer_expression t None) arguments in
      { shape = Record (List.map2 (fun name (field : value) -> name, field.shape)
                          (Array.to_list names) fields);
        stages = None }
  | Pmakeblock (0, Lambda.Blk_record labels, Asttypes.Mutable, _), _
    when Array.length labels = 1
         && Array.length labels = List.length arguments
         && String.equal labels.(0) "contents" ->
      (* A mutable [contents] cell whose value does not establish a callable
         record remains a scalar storage block, including the float-cell
         projection below.  Never give mutable blocks general callable
         provenance from an expected CMI arrow. *)
      List.iter (fun argument -> ignore (infer_expression t None argument)) arguments;
      { shape = Non_function; stages = None }
  | Pmakearray ((Lambda.Pgenarray | Lambda.Paddrarray | Lambda.Pintarray), _), _ ->
      let elements = List.map (infer_expression t None) arguments in
      { shape = Array (List.map (fun (element : value) -> element.shape) elements);
        stages = None }
  | ((Lambda.Psetfield _ | Lambda.Psetfield_computed _
     | Lambda.Parraysetu _ | Lambda.Parraysets _), target :: remaining) ->
      let target_value = infer_expression t None target in
      List.iter (fun argument -> ignore (infer_expression t None argument)) remaining;
      if mutation_shape_unsafe t target_value.shape then
        error "mutation of a callable-containing container is outside the typed call subset";
      { shape = Non_function; stages = None }
  | Pmakeblock _, _ | Psetglobal _, _ | Pfield _, _ | Pfloatfield _, _ ->
      List.iter (fun argument -> ignore (infer_expression t None argument)) arguments;
      { shape = Non_function; stages = None }
  | _ ->
      List.iter (fun argument -> ignore (infer_expression t None argument)) arguments;
      unknown_value

and nth_value unit index =
  let runtime_fields =
    List.filter_map
      (function
        | Types.Sig_value (id, _, _) | Types.Sig_typext (id, _, _, _) -> Some (Ident.name id)
        | Types.Sig_module (id, _, declaration, _, _) ->
            (match declaration.Types.md_type with
             | Types.Mty_alias _ -> None
             | _ -> Some (Ident.name id))
        | Types.Sig_type _ | Types.Sig_modtype _ | Types.Sig_class _ | Types.Sig_class_type _ -> None)
      unit.cmi.cmi_sign
  in
  match List.nth_opt runtime_fields index with
  | Some name -> (name, List.assoc_opt name unit.values)
  | None -> error ("import field exceeds actual CMI exports for " ^ unit.cmi.cmi_name)

let analyze t expression =
  match expression with
  | Lambda.Lprim (Psetglobal root, [ body ], _) ->

      (* Export identifiers are recovered from the canonical root's own Lambda
         binding order, never from source text or nominal runtime blocks. *)
      let rec seed_exports expression =
        match expression with
        | Lambda.Llet (_, _, id, _, body) ->
            (match List.assoc_opt (Ident.name id) t.current.values with
            | Some description -> bind t id (cmi_value description)
            | None -> (
                match local_type t id Unknown with
                | Unknown -> ()
                | shape -> bind t id { shape; stages = None }));
            seed_exports body
        | Lletrec (bindings, body) ->
            List.iter
              (fun (binding : Lambda.rec_binding) ->
                match List.assoc_opt (Ident.name binding.id) t.current.values with
                | Some description -> bind t binding.id (cmi_value description)
                | None -> (
                    match local_type t binding.id Unknown with
                    | Unknown -> ()
                    | shape -> bind t binding.id { shape; stages = None }))
              bindings;
            seed_exports body
        | _ -> ()
      in
      seed_exports body;
      ignore (infer_expression t None body)
  | _ -> error "canonical Wasm root initialization expected"

let application t apply =
  match List.find_opt (fun (candidate, _) -> candidate == apply) t.applications with
  | Some (_, target) -> target
  | None -> error "application has not been statically validated"

let language t name =
  match List.assoc_opt name t.current.values with
  | Some description when description.parameters <> [] -> Some description
  | _ -> None

let representation t name = (lookup_description t.current name).representation

let bound = 1024

let load file =
  let path = file in
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr channel) (fun () ->
    let length = in_channel_length channel in
    if length < 64 || length > 64 * 1024 * 1024 then error "CMI size is outside the private bound";
    let bytes = really_input_string channel length in
    if Filename.extension file <> ".cmi" || (not (String.starts_with ~prefix:"Caml1999I" bytes)) then
      error ("no actual OCaml CMI interface: " ^ file);
    try Cmi_format.read_cmi file
    with Sys_error _ | End_of_file | Failure _ | Invalid_argument _ ->
      error ("unavailable actual CMI interface: " ^ file))

let add_directory directories directory =
  if List.mem directory !directories then () else directories := directory :: !directories

let own_values cmi =
  List.filter_map
    (fun item ->
      match item with
      | Types.Sig_value (id, description, _) -> Some (Ident.name id, description)
      | _ -> None)
    cmi.Cmi_format.cmi_sign

let add_dtype directories file _name = add_directory directories (Filename.dirname file)

let load_cmi directories file =
  let cmi = load file in
  List.iter (add_dtype directories file) cmi.Cmi_format.cmi_crcs;
  { cmi; values = [] }

let records_of units =
  List.concat_map
    (fun (unit : unit_cmi) ->
      List.filter_map
        (fun item ->
          match item with
          | Types.Sig_type (id, declaration, _, _) -> (
              match declared_labels declaration with
              | None -> None
              | Some fields ->
                  let full_name =
                    if Ident.persistent id then unit.cmi.cmi_name ^ "." ^ Ident.name id
                    else Ident.name id
                  in
                  Some (full_name, (declaration.Types.type_params, fields)))
          | _ -> None)
        unit.cmi.cmi_sign)
    units

let populate records (unit : unit_cmi) =
  { unit with
    values = List.map (fun (name, description) -> (name, type_description (ref records) unit.cmi description.Types.val_type)) (own_values unit.cmi) }

let find_dependency directories unit =
  if String.length unit = 0 || unit.[0] <> Char.uppercase_ascii unit.[0] then
    error ("invalid imported compilation unit: " ^ unit);
  let filename = String.uncapitalize_ascii unit ^ ".cmi" in
  let candidates = List.map (fun directory -> Filename.concat directory filename) !directories in
  match List.find_opt (fun candidate -> Sys.file_exists candidate && not (Sys.is_directory candidate)) candidates with
  | None -> error ("no actual CMI for import " ^ unit ^ " (searched " ^ String.concat "," candidates ^ ")")
  | Some file -> file

let analyze_program (capture : Melange_wasm_capture.t) =
  let directories = ref [] in
  List.iter (add_directory directories) (Load_path.get_path_list ());
  let output_prefix =
    match capture.Melange_wasm_capture.output_prefix with
    | Melange_wasm_capture.Known output -> output
    | Unknown { reason } | Error { message = reason } -> error ("Lambda capture output location unavailable: " ^ reason)
  in
  let source_module =
    match capture.Melange_wasm_capture.module_name with
    | Melange_wasm_capture.Known name -> name
    | Unknown { reason } | Error { message = reason } -> error ("Lambda capture compilation unit unavailable: " ^ reason)
  in
  let current = load_cmi directories (output_prefix ^ ".cmi") in
  if not (String.equal current.cmi.cmi_name source_module) then error "own CMI and Lambda compilation unit differ";
  let dependencies =
    List.map
      (fun name ->
        let path = find_dependency directories name in
        let cmi = load_cmi directories path in
        let expected =
          match List.assoc_opt name current.cmi.cmi_crcs with
          | Some (Some crc) -> crc
          | None | Some None -> error ("import " ^ name ^ " has no own CMI CRC")
        in
        if not (String.equal cmi.cmi.cmi_name name) then error ("CMI unit mismatch for " ^ name);
        let crc_matches =
          match List.assoc_opt name cmi.cmi.cmi_crcs with
          | Some (Some actual) -> Digest.equal actual expected
          | None | Some None -> false
        in
        if not crc_matches then
          error ("CMI CRC mismatch for " ^ name);
        (name, cmi))
      (List.sort_uniq compare (List.map Ident.name (Ident.Set.elements capture.program.required_globals)))
  in
  let units = current :: List.map snd dependencies in
  let records = records_of units in
  let current = populate records current in
  List.iter (fun (_, (description : type_description)) -> if List.length description.parameters > max_arity then error "export arrow exceeds 16") current.values;
  let dependencies = List.map (fun (name, unit) -> (name, populate records unit)) dependencies in
  List.iter
    (fun (unit_name, (unit : unit_cmi)) ->
      List.iter
        (fun (_, (description : type_description)) ->
          if List.length description.parameters > max_arity then
            error ("dependency " ^ unit_name ^ " exports closure language arity exceeding 16"))
        unit.values)
    dependencies;
  let local_types =
    List.map
      (fun (id, ty) -> id, shape_of_type records [] ty)
      capture.Melange_wasm_capture.local_types
  in
  let t =
    { current; dependencies; local_types; records; shapes = ref []; applications = [];
      substitutions = ref []; next_variable = ref (-1) }
  in
  analyze t capture.program.code;
  let rec take count values =
    if count = 0 then []
    else
      match values with
      | [] -> []
      | value :: rest -> value :: take (count - 1) rest
  in
  let describe_export id (description : type_description) =
    let full_count = List.length description.parameters in
    if full_count = 0 then description
    else
      let runtime_arity =
        let rec first_positive_stage = function
          | [] -> full_count
          | 0 :: rest -> first_positive_stage rest
          | arity :: _ -> arity
        in
        match value t id with
        | Some { stages = Some stages; _ } -> first_positive_stage stages
        | Some { stages = None; _ } | None -> full_count
      in
      if runtime_arity > full_count then
        error ("source runtime arity exceeds full CMI arrows for " ^ Ident.name id);
      let result =
        match List.nth_opt description.residuals (runtime_arity - 1) with
        | Some result -> result
        | None -> error ("missing residual CMI result for " ^ Ident.name id)
      in
      { description with parameters = take runtime_arity description.parameters; result }
  in
  let values =
    List.map
      (fun (name, description) ->
        match
          List.find_opt (fun id -> String.equal (Ident.name id) name) capture.export_identifiers
        with
        | Some id -> (name, describe_export id description)
        | None -> (name, description))
      current.values
  in
  { t with current = { current with values } }

let canonical = Cmi_type.canonical

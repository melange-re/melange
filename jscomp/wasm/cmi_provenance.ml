module Struct_shape = Shape
open Melange_compiler_libs
module Shape = Struct_shape

type declaration = {
  owner : string;
  identity : Ident.t;
  uid : Types.Uid.t;
  parameters : Types.type_expr list;
  fields : (string * Types.type_expr) list;
}
type records = declaration list

type variant_declaration = {
  owner : string;
  owner_crc : Digest.t;
  identity : Ident.t;
  uid : Types.Uid.t;
  declaration : Types.type_declaration;
}

type variants = variant_declaration list

(* This is the compiler's qualified standard-library identity, not a match on
   the last type-constructor name.  The concrete Stdlib CMI declaration is
   [type 'a ref = { mutable contents : 'a }].  Local and provider-defined types
   named [ref] have unrelated declaration identities and never take this path. *)
let stdlib_ref_path =
  Path.Pdot (Path.Pident (Ident.create_persistent "Stdlib"), "ref")

let is_stdlib_ref path = Path.same path stdlib_ref_path

exception Error of string

let fail message = raise (Error message)

let declarations_of_cmi cmi =
  List.filter_map
    (function
      | Types.Sig_type (identity, declaration, _, _) ->
          (match declaration.Types.type_kind with
          | Types.Type_record (labels, Types.Record_regular)
            when declaration.Types.type_manifest = None ->
              let fields =
                List.map
                  (fun (label : Types.label_declaration) -> Ident.name label.ld_id, label.ld_type)
                  labels
              in
              Some {
                owner = cmi.Cmi_format.cmi_name;
                identity;
                uid = declaration.Types.type_uid;
                parameters = declaration.Types.type_params;
                fields;
              }
          | Types.Type_record _ | Types.Type_abstract _ | Types.Type_open
          | Types.Type_variant _ | Types.Type_external _ -> None)
      | Types.Sig_value _ | Types.Sig_module _ | Types.Sig_modtype _
      | Types.Sig_class _ | Types.Sig_class_type _ | Types.Sig_typext _ -> None)
    cmi.Cmi_format.cmi_sign

let records_of_cmi = declarations_of_cmi
let records_of_cmis cmis = List.concat_map declarations_of_cmi cmis

let variant_declarations_of_cmi cmi =
  let owner_crc =
    match List.assoc_opt cmi.Cmi_format.cmi_name cmi.Cmi_format.cmi_crcs with
    | Some (Some digest) -> digest
    | Some None -> fail ("missing own CMI digest for " ^ cmi.Cmi_format.cmi_name)
    | None -> fail ("missing own CMI CRC for " ^ cmi.Cmi_format.cmi_name)
  in
  List.filter_map
    (function
      | Types.Sig_type (identity, declaration, _, _) ->
          (match declaration.Types.type_kind with
           | Types.Type_variant _ ->
               Some {
                 owner = cmi.Cmi_format.cmi_name;
                 owner_crc;
                 identity;
                 uid = declaration.Types.type_uid;
                 declaration;
               }
           | Types.Type_record _ | Types.Type_abstract _ | Types.Type_open
           | Types.Type_external _ -> None)
      | Types.Sig_value _ | Types.Sig_module _ | Types.Sig_modtype _
      | Types.Sig_class _ | Types.Sig_class_type _ | Types.Sig_typext _ -> None)
    cmi.Cmi_format.cmi_sign

let variants_of_cmi cmi = variant_declarations_of_cmi cmi
let variants_of_cmis cmis = List.concat_map variant_declarations_of_cmi cmis

let rec contains_callable (shape : Shape.t) =
  match shape with
  | Shape.Arrow _ -> true
  | Tuple fields | Array fields -> List.exists contains_callable fields
  | List element -> contains_callable element
  | Record fields -> List.exists (fun (_, field) -> contains_callable field) fields
  | Unknown | Non_function | Variable _ -> false

let rec contains_value (value : Shape.value) =
  contains_callable value.Shape.shape
  || (match value.stages with Some (_ :: _) -> true | None | Some [] -> false)
  || (match value.nested with
      | None -> false
      | Some (Result body) -> contains_value body
      | Some (Fields fields) -> List.exists contains_value fields)

let unique = function [declaration] -> Some declaration | [] | _ :: _ :: _ -> None

let lookup_with ~owner_of ~identity_of ~uid_of ~owner ?local_annotations declarations path =
  let local identity =
    (* CMI saving can renumber a source-local [Ident.t]. Only a path supplied
       by the Typedtree capture and only in that same owning CMI may instead
       use its declaration UID. The exact signature identity remains the
       ordinary lookup. Neither case uses names, nor searches another CMI. *)
    match local_annotations with
    | Some (annotation_owner, annotations) when String.equal owner annotation_owner ->
        (* Repeated binders may observe the same declaration more than once.
           Deduplicate identical UIDs; genuinely different UIDs for one source
           path stay unresolved rather than choosing an annotation by order. *)
        (match
           List.fold_left
             (fun uids (candidate, uid) ->
               if not (Ident.same candidate identity) then uids
               else if List.exists (Types.Uid.equal uid) uids then uids
               else uid :: uids)
             [] annotations
         with
        | [ uid ] ->
            List.filter
              (fun declaration ->
                String.equal (owner_of declaration) owner
                && Types.Uid.equal (uid_of declaration) uid)
              declarations
        | [] -> []
        | _ :: _ :: _ -> [])
    | None | Some _ -> []
  in
  let candidates =
    match path with
    | Path.Pident identity when not (Ident.persistent identity) ->
        (* A local CMI path retains its declaration's exact identity.  It may
           be resolved only in the CMI which owns the containing declaration;
           an importer-local name or stamp-prefix match is not provenance. *)
        let exact =
          List.filter
            (fun declaration ->
              String.equal (owner_of declaration) owner
              && Ident.same (identity_of declaration) identity)
            declarations
        in
        (match exact with [] -> local identity | _ :: _ -> exact)
    | Path.Pdot (Path.Pident identity, name) when Ident.persistent identity ->
        (* Export-qualified paths name the actual provider CMI, never whichever
           same-named local declaration happened to precede it in a table. *)
        List.filter
          (fun declaration ->
            String.equal (owner_of declaration) (Ident.name identity)
            && String.equal (Ident.name (identity_of declaration)) name)
          declarations
    | Path.Pident _ | Path.Pdot _ | Path.Papply _ | Path.Pextra_ty _ -> []
  in
  unique candidates

let lookup =
  lookup_with
    ~owner_of:(fun (declaration : declaration) -> declaration.owner)
    ~identity_of:(fun declaration -> declaration.identity)
    ~uid_of:(fun declaration -> declaration.uid)

let variant_of_path ~owner ~variants ?local_annotations path =
  lookup_with
    ~owner_of:(fun (declaration : variant_declaration) -> declaration.owner)
    ~identity_of:(fun declaration -> declaration.identity)
    ~uid_of:(fun declaration -> declaration.uid)
    ~owner ?local_annotations variants path

let constructors declaration =
  match declaration.declaration.Types.type_kind with
  | Types.Type_variant (constructors, _) -> constructors
  | Types.Type_record _ | Types.Type_abstract _ | Types.Type_open
  | Types.Type_external _ -> []

let constructors_of_uid variants uid =
  List.concat_map
    (fun declaration ->
      List.filter_map
        (fun (constructor : Types.constructor_declaration) ->
          if Types.Uid.equal constructor.cd_uid uid then Some (declaration, constructor)
          else None)
        (constructors declaration))
    variants
let shape_of_type ~owner ~records ?local_annotations variables ty =
  let rec from_type owner variables ty =
    match Types.get_desc ty with
    | Types.Tarrow (Asttypes.Nolabel, parameter, result, _) ->
        Shape.Arrow (from_type owner variables parameter, from_type owner variables result)
    | Types.Tarrow _ -> fail "optional or labelled CMI arrow"
    | Types.Tvar _ ->
        Option.value (List.assoc_opt (Types.get_id ty) variables) ~default:(Shape.Variable (Types.get_id ty))
    | Types.Ttuple elements ->
        if List.exists (fun (label, _) -> label <> None) elements then
          fail "labelled CMI tuple";
        Tuple (List.map (fun (_, element) -> from_type owner variables element) elements)
    | Types.Tconstr (path, [], _)
      when Path.same path Predef.path_int || Path.same path Predef.path_bool
           || Path.same path Predef.path_char || Path.same path Predef.path_exn
           || Path.same path Predef.path_string || Path.same path Predef.path_bytes
           || Path.same path Predef.path_unit ->
        Non_function
    | Types.Tconstr (path, [argument], _) when Path.same path Predef.path_list ->
        List (from_type owner variables argument)
    | Types.Tconstr (path, [argument], _) when Path.same path Predef.path_array ->
        Array [from_type owner variables argument]
    | Types.Tconstr (path, [argument], _) when is_stdlib_ref path ->
        Record ["contents", from_type owner variables argument]
    | Types.Tconstr (path, arguments, _) ->
        (match lookup ~owner ?local_annotations records path with
        | Some declaration when List.compare_lengths declaration.parameters arguments = 0 ->
            let variables =
              List.map2
                (fun parameter argument -> Types.get_id parameter, from_type owner variables argument)
                declaration.parameters arguments @ variables
            in
            Record
              (List.map
                 (fun (name, field) -> name, from_type declaration.owner variables field)
                 declaration.fields)
        | Some _ | None -> Unknown)
    | Types.Tpoly (body, []) | Types.Tsubst (body, _) -> from_type owner variables body
    | Types.Texpand _ | Types.Tpoly _ | Types.Tunivar _ | Types.Tobject _
    | Types.Tfield _ | Types.Tnil | Types.Tvariant _ | Types.Tpackage _
    | Types.Tfunctor _ | Types.Tlink _ -> Unknown
  in
  from_type owner variables ty

let rec arrow_count ty =
  match Types.get_desc ty with
  | Types.Tarrow (Asttypes.Nolabel, _, result, _) -> 1 + arrow_count result
  | Types.Tarrow _ -> fail "optional or labelled CMI arrow"
  | _ -> 0

let drop_arrows count expression =
  let rec loop remaining expression =
    if remaining = 0 then expression
    else
      match Types.get_desc expression with
      | Types.Tarrow (Asttypes.Nolabel, _, result, _) -> loop (remaining - 1) result
      | Types.Tarrow _ -> fail "optional or labelled CMI arrow"
      | _ -> fail "CMW activation exceeds the actual CMI arrow chain"
  in
  if count > arrow_count expression then fail "CMW activation exceeds the actual CMI arrow chain";
  loop count expression

(* Return each field's declaring owner along with its instantiated CMI type.
   This matters when a resolved external record has fields whose bare local
   paths belong to that provider, not to the importer that named the record. *)
let field_types ~owner records ~count ty =
  let rec resolve owner ty =
    match Types.get_desc ty with
    | Types.Ttuple elements -> Some (List.map (fun (_, field) -> owner, field) elements)
    | Types.Tconstr (path, _, _) when Path.same path Predef.path_list -> None
    | Types.Tconstr (path, [element], _) when Path.same path Predef.path_array ->
        Some (List.init count (fun _ -> owner, element))
    | Types.Tconstr (path, [element], _) when is_stdlib_ref path -> Some [owner, element]
    | Types.Tconstr (path, arguments, _) ->
        (match lookup ~owner records path with
        | Some declaration when List.compare_lengths declaration.parameters arguments = 0 ->
            let instantiate (_, label_type) =
              try Ctype.apply Env.empty declaration.parameters label_type arguments
              with Ctype.Cannot_apply | Invalid_argument _ ->
                fail "CMI record arguments cannot establish callable provenance"
            in
            Some
              (List.map
                 (fun (_, label_type) -> declaration.owner, instantiate ((), label_type))
                 declaration.fields)
        | Some _ | None -> None)
    | Types.Tpoly (body, []) | Types.Tsubst (body, _) -> resolve owner body
    | Types.Tarrow _ | Types.Texpand _ | Types.Tvar _
    | Types.Tpoly _ | Types.Tunivar _ | Types.Tobject _ | Types.Tfield _
    | Types.Tnil | Types.Tvariant _ | Types.Tpackage _ | Types.Tfunctor _
    | Types.Tlink _ -> None
  in
  (* Lists use the two physical cons fields rather than a record declaration. *)
  match Types.get_desc ty with
  | Types.Tconstr (path, [element], _) when Path.same path Predef.path_list ->
      Some [owner, element; owner, ty]
  | _ -> resolve owner ty

let validate ~owner ~records declared (actual : Shape.value) =
  let steps = ref 0 in
  let tick depth =
    incr steps;
    if !steps > 16384 || depth > Shape.max_depth then
      fail "CMI/CMW provenance exceeds the bounded recursive comparison"
  in
  let rec require_shape depth expected (actual : Shape.t) =
    tick depth;
    match expected, actual with
    | Shape.Unknown, _ | Variable _, _ ->
        (* An unresolved type cannot manufacture an arrow, but retaining
           ordinary non-callable physical structure remains valid evidence. *)
        if contains_callable actual then fail "CMW adds callable structure not present in the actual CMI"
    | Non_function, actual ->
        if contains_callable actual then fail "CMW adds callable structure to a non-callable CMI value"
    | Arrow (expected_parameter, expected_result), Arrow (actual_parameter, actual_result) ->
        require_shape (depth + 1) expected_parameter actual_parameter;
        require_shape (depth + 1) expected_result actual_result
    | Arrow _, _ -> fail "CMW erases or changes an arrow required by the actual CMI"
    | Tuple expected, Tuple actual when List.compare_lengths expected actual = 0 ->
        List.iter2 (require_shape (depth + 1)) expected actual
    | List expected, List actual -> require_shape (depth + 1) expected actual
    | Array expected, Array actual when List.compare_lengths expected actual = 0 ->
        List.iter2 (require_shape (depth + 1)) expected actual
    | Array [expected], Array actual -> List.iter (require_shape (depth + 1) expected) actual
    | Record expected, Record actual when List.compare_lengths expected actual = 0 ->
        List.iter2
          (fun (expected_name, expected) (actual_name, actual) ->
            if not (String.equal expected_name actual_name) then
              fail "CMW record field identities differ from the actual CMI";
            require_shape (depth + 1) expected actual)
          expected actual
    | expected, actual ->
        if contains_callable expected || contains_callable actual then
          fail "CMW erases, changes, or adds retained callable evidence"
  in
  let rec value depth owner ty (actual : Shape.value) =
    tick depth;
    require_shape depth (shape_of_type ~owner ~records [] ty) actual.shape;
    (match actual.stages with
    | Some stages when List.exists (fun arity -> arity < 0 || arity > 16) stages ->
        fail "invalid physical activation arity"
    | None | Some _ -> ());
    match actual.nested with
    | None ->
        (match actual.stages with
        | Some stages when List.exists (fun arity -> arity > 0) stages ->
            fail
              ("CMW activation does not agree with CMI residual staging: " ^
               "CMW physical stages lack their callable result boundary")
        | None | Some _ -> ())
    | Some (Shape.Fields fields) ->
        (match actual.stages with
        | Some stages when List.exists (fun arity -> arity > 0) stages ->
            fail
              ("CMW activation does not agree with CMI residual staging: " ^
               "CMW physical stages lack their callable result boundary")
        | None | Some _ -> ());
        (match field_types ~owner records ~count:(List.length fields) ty with
        | Some types when List.compare_lengths types fields = 0 ->
            List.iter2
              (fun (field_owner, field_type) field -> value (depth + 1) field_owner field_type field)
              types fields
        | Some _ -> fail "CMW physical fields differ from the actual CMI container"
        | None ->
            if List.exists contains_value fields then
              fail "CMW creates callable fields without a resolvable actual CMI structure")
    | Some (Shape.Result body) ->
        let activation, remaining_stages =
          match actual.stages with
          | Some (activation :: remaining) -> activation, remaining
          | None | Some [] ->
              fail
                ("CMW activation does not agree with CMI residual staging: " ^
                 "CMW result activation has no physical source stage")
        in
        let remaining =
          if activation = 0 then ty
          else drop_arrows activation ty
        in
        (match shape_of_type ~owner ~records [] remaining with
        | Shape.Unknown | Shape.Variable _ ->
            if contains_callable body.Shape.shape then
              fail "CMW creates a callable result without a resolvable CMI residual"
        | Shape.Non_function ->
            if Option.is_some body.Shape.stages then
              fail "CMW creates activation for a non-callable CMI residual"
        | Shape.Arrow _ -> ()
        | Shape.Tuple _ | Shape.List _ | Shape.Array _ | Shape.Record _ -> ());
        value (depth + 1) owner remaining body;
        (* The queue is redundant physical evidence and must agree exactly
           with the recursive activation chain.  CMI proves the residual arrow
           type, but it cannot distinguish one two-argument closure from two
           unary closures.  Validate the complete queue at every retained
           result boundary; [None] and [Some []] both mean no residual stage.
           Check the CMI residual first so existing type/shape diagnostics are
           not hidden by a secondary queue inconsistency. *)
        let body_stages = Option.value body.Shape.stages ~default:[] in
        if remaining_stages <> body_stages then
          fail
            ("CMW activation does not agree with CMI residual staging: " ^
             if remaining_stages = [] then
               "CMW continues physical staging beyond its retained result boundary"
             else
               "CMW residual staging differs from its physical result boundary")
  in
  try
    value 0 owner declared actual;
    None
  with
  | Error message -> Some message
  | Stack_overflow -> Some "CMI/CMW recursive provenance comparison exceeded the stack bound"

open Melange_compiler_libs

module Contract = Variant_contract_standalone_probe.Variant_contract
module Capture = Melange_wasm_capture

let failed label = function
  | Error message -> Printf.printf "expected rejection [%s]: %s\n" label message
  | Ok _ -> failwith ("corrupt evidence accepted: " ^ label)

let get label = function
  | Ok value -> value
  | Error message -> failwith (label ^ ": " ^ message)

let rec is_concrete path typ =
  match Types.get_desc typ with
  | Types.Tconstr (actual, [], _) -> Path.same actual path
  | Types.Tlink body | Types.Tsubst (body, _) | Types.Tpoly (body, []) ->
      is_concrete path body
  | _ -> false

let rec arrows ty =
  match Types.get_desc ty with
  | Types.Tarrow (Asttypes.Nolabel, _, body, _) -> 1 + arrows body
  | Types.Tlink body | Types.Tsubst (body, _) | Types.Tpoly (body, []) -> arrows body
  | _ -> 0

let rec integer_arrows ty =
  match Types.get_desc ty with
  | Types.Tarrow (Asttypes.Nolabel, parameter, body, _) ->
      if not (is_concrete Predef.path_int parameter) then
        failwith "function payload parameter is not int";
      1 + integer_arrows body
  | Types.Tlink body | Types.Tsubst (body, _) | Types.Tpoly (body, []) ->
      integer_arrows body
  | _ when is_concrete Predef.path_int ty -> 0
  | _ ->
      Printtyp.type_expr Format.str_formatter ty;
      failwith ("function payload does not end in int: " ^ Format.flush_str_formatter ())

let rec residual_width ty =
  match Types.get_desc ty with
  | Types.Tarrow (Asttypes.Nolabel, parameter, body, _)
    when is_concrete Predef.path_unit parameter ->
      assert (integer_arrows body = 0);
      0
  | Types.Tlink body | Types.Tsubst (body, _) | Types.Tpoly (body, []) ->
      residual_width body
  | _ -> integer_arrows ty

let () =
  if Array.length Sys.argv < 3 then invalid_arg "probe.cmi probe.cmt [dependency.cmi ...]";
  let current = Cmi_format.read_cmi Sys.argv.(1) in
  let cmt = Cmt_format.read_cmt Sys.argv.(2) in
  let typedtree =
    match cmt.Cmt_format.cmt_annots with
    | Implementation structure -> structure
    | _ -> failwith "fixture does not contain a Typedtree structure"
  in
  let local_declaration_uids =
    List.concat_map (fun (item : Typedtree.structure_item) ->
        match item.str_desc with
        | Typedtree.Tstr_type (_, declarations) ->
            List.map (fun (declaration : Typedtree.type_declaration) ->
                declaration.typ_id, declaration.typ_type.type_uid) declarations
        | _ -> []) typedtree.str_items
  in
  (* Local list/bool are intrinsics; optional CMI arguments are exact imported
     providers whose signatures and CRCs must agree with the consumer. *)
  let dependencies =
    Array.to_list (Array.sub Sys.argv 3 (Array.length Sys.argv - 3))
    |> List.map Cmi_format.read_cmi
  in
  let make ~current =
    Contract.of_typedtree ~module_name:current.Cmi_format.cmi_name
      ~local_declaration_uids
      ~local_pattern_annotations:(Melange_wasm_capture.local_pattern_annotations typedtree)
      ~current ~dependencies typedtree
  in
  let t = get "real source capture" (make ~current) in
  get "all typed constructors" (Contract.check_source t);
  let descriptions = ref [] in
  let constructor_instances =
    ref ([] : (Data_types.constructor_description * Types.type_expr) list) in
  let record_instance description instance =
    constructor_instances := (description, instance) :: !constructor_instances
  in
  let expr self (node : Typedtree.expression) =
    (match node.exp_desc with
     | Texp_construct (_, description, _) ->
         descriptions := description :: !descriptions;
         record_instance description node.exp_type
     | _ -> ());
    Tast_iterator.default_iterator.expr self node
  in
  let pat : type k. _ -> k Typedtree.general_pattern -> unit = fun self node ->
    (match node.pat_desc with
     | Tpat_construct (_, description, _, _) ->
         descriptions := description :: !descriptions;
         record_instance description node.pat_type
     | _ -> ());
    Tast_iterator.default_iterator.pat self node
  in
  let iterator = { Tast_iterator.default_iterator with expr; pat } in
  iterator.structure iterator typedtree;
  !constructor_instances |> List.iter (fun (description, instance) ->
      let constructor = get description.Data_types.cstr_name
          (Contract.source_constructor t ~instance description) in
      Printf.printf "constructor %s: components=%d arrows=%s ordinal=%s\n"
        (Contract.constructor_name constructor)
        (Contract.component_count constructor)
        (String.concat ","
           (List.map (fun typ -> string_of_int (arrows typ))
              (Contract.component_types constructor)))
        (match Contract.constructor_representation constructor with
         | Constant n -> "constant " ^ string_of_int n
         | Block n -> "block " ^ string_of_int n));
  let find name =
    match List.find_opt (fun (description, _) ->
        String.equal description.Data_types.cstr_name name) !constructor_instances with
    | Some (description, instance) -> get name
        (Contract.source_constructor t ~instance description)
    | None -> failwith (name ^ " not present in this fixture")
  in
  (match current.Cmi_format.cmi_name with
   | "Variant_rec" ->
       let add = find "Add" in
       assert (Contract.component_count add = 1);
       (match List.find_opt (fun (annotation : Capture.pattern_annotation) ->
            Types.Uid.equal annotation.constructor (Contract.constructor_uid add))
            (Melange_wasm_capture.local_pattern_annotations typedtree) with
        | Some annotation ->
            let binding = get "exact Add/n binding"
                (Contract.binder t add annotation.identity) in
            assert (Types.eq_type (Contract.source_type binding) annotation.typ);
            assert (Contract.source_value_kind binding = annotation.value_kind);
            assert (Ident.same (Contract.binder_identity binding) annotation.identity);
            assert (Types.Uid.equal (Contract.binder_uid binding) annotation.uid);
            assert (Contract.binding_component binding = 0);
            failed "absent source binder"
              (Contract.binder t add (Ident.create_local "no_such_binder"));
            let stop = find "Stop" in
            failed "constant projection" (Contract.projection stop 0)
        | None -> failwith "Add source binder n was not captured")
   | "Variant_payload" ->
       let call = find "Call" in
       (match Contract.component_types call with
                | [typ] -> assert (integer_arrows typ = 16)
                | _ -> failwith "Call did not preserve its single function component");
       let unit = find "()" in
       assert (Contract.constructor_representation unit = Contract.Constant 0);
       (match Contract.origin (get "unit declaration"
                 (Contract.declaration_of_type t ~owner:current.Cmi_format.cmi_name
                    Predef.type_unit)) with
        | Unit -> ()
        | Ordinary _ | Boolean | List -> failwith "unit was misclassified");
       Printf.printf "function payload total arrows: 16\n";
       let step = find "Step" in
       (match Contract.component_types step with
        | [boolean; integer] ->
            (match Types.get_desc boolean, Types.get_desc integer with
             | Types.Tconstr (b, [], _), Types.Tconstr (i, [], _) ->
                 assert (Path.same b Predef.path_bool && Path.same i Predef.path_int)
             | _ -> failwith "Step did not retain its bool/int tuple components")
        | _ -> failwith "Step did not preserve two components");
       let payload_arities =
         !constructor_instances
         |> List.filter_map (fun (description, instance) ->
             if String.equal description.Data_types.cstr_name "Arity" then
               let constructor = get "instantiated function-payload constructor"
                   (Contract.source_constructor t ~instance description) in
               let declaration = get "instantiated payload declaration"
                   (Contract.declaration_of_type t ~owner:current.Cmi_format.cmi_name instance) in
               (match Contract.constructors declaration, Contract.origin declaration with
                | [selected], Ordinary _ ->
                    assert (Types.Uid.equal (Contract.constructor_uid selected)
                              (Contract.constructor_uid constructor))
                | [], _ -> failwith "missing payload declaration constructor"
                | _, Ordinary _ -> failwith "ambiguous payload declaration constructor"
                | _, Boolean | _, List | _, Unit -> failwith "payload declaration became intrinsic");
               match Contract.component_types constructor with
               | [typ] -> Some (residual_width typ)
               | _ -> failwith "Arity did not preserve its single component"
             else None)
         |> List.sort_uniq compare
       in
       assert (payload_arities = List.init 17 Fun.id);
       Printf.printf
         "function payloads: integer-argument widths 0 through 16 (zero uses unit -> int)\n"
   | "Variant_provider" ->
       let one = find "One" in
       assert (Contract.component_count one = 1)
   | "Variant_consumer" ->
       let description, instance = List.find (fun (description, instance) ->
           String.equal description.Data_types.cstr_name "One"
           && match Types.get_desc instance with
              | Types.Tconstr (_, [argument], _) ->
                  (match Types.get_desc argument with
                   | Types.Tconstr (path, [], _) -> Path.same path Predef.path_int
                   | _ -> false)
              | _ -> false) !constructor_instances in
       let one = get "imported constructor"
           (Contract.source_constructor t ~instance description) in


       (match Contract.component_types one with
        | [typ] ->
            (match Types.get_desc typ with
             | Types.Tconstr (path, [], _) when Path.same path Predef.path_int -> ()
             | _ -> failwith "imported 'a did not become int")
        | _ -> failwith "imported One is not a single-field constructor");
       let declaration = get "imported declaration"
           (Contract.declaration_of_type t ~owner:"Variant_consumer" instance) in
       (match Contract.origin declaration with
        | Ordinary { owner; _ } -> assert (String.equal owner "Variant_provider")
        | Boolean | List | Unit -> failwith "imported variant became a predefined intrinsic");
       failed "unrelated constructor occurrence type"
         (Contract.source_constructor t
            ~instance:(Ctype.newconstr Predef.path_int []) description);
       failed "wrong constructor tag"
         (Contract.source_constructor t ~instance
              { description with cstr_tag = Cstr_constant 0 });
       failed "wrong constructor partitions"
         (Contract.source_constructor t ~instance
              { description with
                cstr_consts = description.Data_types.cstr_consts + 1 });
       failed "wrong debug name"
         (Contract.source_constructor t ~instance
              { description with cstr_name = "Two" });
       let provider_path =
         match Types.get_desc instance with
         | Types.Tconstr (path, [_], _) -> path
         | Types.Tconstr _ | Types.Tvar _ | Types.Tlink _ | Types.Tpoly _
         | Types.Tunivar _ | Types.Tarrow _ | Types.Ttuple _ | Types.Tsubst _
         | Types.Tobject _ | Types.Tfield _ | Types.Tnil | Types.Tvariant _
         | Types.Tpackage _ | Types.Tfunctor _ | Types.Texpand _ ->
             failwith "imported constructor occurrence is not a unary concrete type"
       in
       failed "same-path wrong source result type"
         (Contract.source_constructor t ~instance
              { description with
                cstr_res = Ctype.newconstr provider_path [Predef.type_bool] });
       failed "same-path wrong source component type"
         (Contract.source_constructor t ~instance
              { description with cstr_args = [Predef.type_bool] });
       failed "concrete source component must not impersonate the raw generic component"
         (Contract.source_constructor t ~instance
              { description with cstr_args = [Predef.type_int] });
       let other = List.find (fun description ->
           String.equal description.Data_types.cstr_name "Two") !descriptions in
       failed "wrong constructor UID with otherwise valid tag"
         (Contract.source_constructor t ~instance
              { description with cstr_uid = other.cstr_uid });

       let without_provider =
         get "local context" (Contract.of_typedtree ~module_name:current.Cmi_format.cmi_name
           ~local_declaration_uids
           ~local_pattern_annotations:(Melange_wasm_capture.local_pattern_annotations typedtree)
           ~current ~dependencies:[] typedtree)
       in
       failed "missing imported declaration"
         (Contract.source_constructor without_provider
            ~instance description);
       List.iter (fun (provider : Cmi_format.cmi_infos) ->
           let wrong = { provider with cmi_crcs =
               List.map (fun (name, _) -> name, Some (Digest.string "wrong-provider-digest"))
                 provider.cmi_crcs } in
           let corrupt = get "corrupt context"
               (Contract.of_typedtree ~module_name:current.Cmi_format.cmi_name
                  ~local_declaration_uids
                  ~local_pattern_annotations:(Melange_wasm_capture.local_pattern_annotations typedtree)
                  ~current ~dependencies:[wrong] typedtree) in
           failed "provider/consumer CRC mismatch" (Contract.source_constructor corrupt
              ~instance description))
         dependencies
   | "Variant_shapes" ->
       let declarations = List.filter_map (fun item ->
           match item with
           | Types.Sig_type (identity, declaration, _, _) ->
               Option.some (identity, declaration, ())
           | Types.Sig_value _ | Types.Sig_typext _ | Types.Sig_module _
           | Types.Sig_modtype _ | Types.Sig_class _ | Types.Sig_class_type _ ->
               Option.none) current.Cmi_format.cmi_sign in
       (match declarations with
        | [identity_empty, empty, (); identity_singleton, singleton, ();
           identity_many, many, ()] ->
            let resolve (identity : Ident.t) (declaration : Types.type_declaration) =
              assert (declaration.type_params = []);
              let path = Path.Pident identity in
              get "CMI declaration"
                (Contract.declaration_of_path t ~owner:"Variant_shapes"
                   ~instance:(Ctype.newconstr path []) path) in
            assert (List.length (Contract.constructors (resolve identity_empty empty)) = 0);
            (match Contract.constructors (resolve identity_singleton singleton) with
             | [sole] ->
                 assert (Contract.constructor_representation sole = Contract.Constant 0)
             | _ -> failwith "singleton has unexpected constructors");
            let many_declaration = resolve identity_many many in
            assert (List.length (Contract.constructors many_declaration) = 16);
            (match List.rev (Contract.constructors many_declaration) with
             | many :: rest ->
                 assert (List.length rest = 15);
                 assert (String.equal (Contract.constructor_name many) "Many");
                 assert (Contract.constructor_representation many = Contract.Block 0);
             | _ -> failwith "many row type has unexpected partition")
        | _ -> failwith "shape fixture did not retain the expected declarations")
   | "Variant_lambda" -> ()
   | name -> failwith ("unexpected unit " ^ name));
  failed "missing own CRC"
    (make ~current:{ current with Cmi_format.cmi_crcs = [] });
  Printf.printf "%s: typed evidence and adversarial checks passed\n" current.Cmi_format.cmi_name

open Melange_compiler_libs

module Contract = Variant_contract_standalone_probe.Variant_contract
module Capture = Melange_wasm_capture

let get label = function
  | Ok value -> value
  | Error message -> failwith (label ^ ": " ^ message)

let reject label = function
  | Error message -> Printf.printf "expected Lambda rejection [%s]: %s\n" label message
  | Ok _ -> failwith ("corrupt Lambda accepted: " ^ label)

let rec walk f expression =
  f expression;
  Lambda.iter_head_constructor (walk f) expression

let head_primitives expression =
  match expression with Lambda.Lprim (primitive, arguments, _) -> Some (primitive, arguments) | _ -> None

let () =
  if Array.length Sys.argv <> 4 then
    invalid_arg "lambda-probe.cmi lambda-probe.cmt stdlib-include-directory";
  let cmi = Cmi_format.read_cmi Sys.argv.(1) in
  let cmt = Cmt_format.read_cmt Sys.argv.(2) in
  let module_name, source =
    match cmt.Cmt_format.cmt_annots, cmt.cmt_modname, cmt.cmt_sourcefile with
    | Implementation saved_tree, name, Some source -> name, (source, saved_tree)
    | Implementation _, _, None -> failwith "missing source filename in CMT"
    | _ -> failwith "missing named Typedtree implementation"
  in
  if not (String.equal module_name "Variant_lambda") then
    failwith "lambda probe requires its Variant_lambda fixture";
  (* Translating a deserialized CMT attempts to resolve dead local value
     addresses. Typecheck and translate the retained source in one real compiler
     environment instead; print-based Lambda parsing supplies no typed evidence. *)
  Melangelib.Initialization.Global.run ();
  Melangelib.Lam_compile_env.reset ();
  Clflags.binary_annotations := false;
  Clflags.dont_write_files := true;
  Clflags.include_dirs := [Sys.argv.(3)];
  Melangelib.Initialization.Perfile.init_path ();
  let env = Melangelib.Initialization.Perfile.initial_env () in
  let source, saved_tree = source in
  let output_prefix = Filename.remove_extension Sys.argv.(1) in
  let unit_info = Unit_info.make ~check_modname:false ~source_file:source Impl output_prefix in
  Env.set_current_unit unit_info;
  let ast =
    let channel = open_in_bin source in
    Fun.protect
      ~finally:(fun () -> close_in channel)
      (fun () ->
        let lexbuf = Lexing.from_channel channel in
        Location.init lexbuf source;
        Location.input_name := source;
        Parse.implementation lexbuf)
  in
  let implementation = Typemod.type_implementation unit_info env ast in
  let tree = implementation.Typedtree.structure in
  ignore (Melangelib.Mel_ast_invariant.check_typed_structure tree);
  (* Prove that the live compiler setup recovers the persisted source evidence;
     this also detects the historical missing Perfile.setup_env failure mode. *)
  let local_declaration_uids (tree : Typedtree.structure) =
    List.concat_map (fun (item : Typedtree.structure_item) ->
        match item.str_desc with
        | Tstr_type (_, declarations) ->
            List.map (fun (declaration : Typedtree.type_declaration) ->
                Ident.name declaration.typ_id, declaration.typ_type.type_uid) declarations
        | _ -> []) tree.str_items
    |> List.sort (fun (left, _) (right, _) -> String.compare left right)
  in
  let live_declarations = local_declaration_uids tree in
  assert (List.length live_declarations = List.length (local_declaration_uids saved_tree));
  List.iter2
    (fun (left_name, left_uid) (right_name, right_uid) ->
       assert (String.equal left_name right_name && Types.Uid.equal left_uid right_uid))
    live_declarations (local_declaration_uids saved_tree);
  let program =
    Translmod.transl_implementation module_name
      (tree, implementation.Typedtree.coercion)
  in
  let program =
    { program with
      Lambda.code = Melangelib.Lambda_simplif.simplify_lambda program.Lambda.code }
  in
  let snapshot =
    Capture.snapshot ~source_filename:Sys.argv.(2) ~output_prefix:Sys.argv.(1)
      ~module_name
      ~export_identifiers:(Translmod.get_export_identifiers ())
      ~typedtree:tree program
  in
  let t = get "of_capture" (Contract.of_capture ~current:cmi ~dependencies:[] snapshot) in
  get "all constructors" (Contract.check_source t);
  let add_description = ref None in
  let stop_description = ref None in
  let list_type = ref None in
  let collect_pattern : type k. k Typedtree.general_pattern -> unit = fun node ->
    match node.pat_desc with
    | Tpat_construct (_, description, _, _) ->
        if String.equal description.Data_types.cstr_name "Add" then
          add_description := Some (description, node.pat_type);
        if String.equal description.Data_types.cstr_name "::" then
          list_type := Some node.pat_type
    | _ -> ()
  in
  let collect self (node : Typedtree.expression) =
    (match node.exp_desc with
     | Texp_construct (_, description, _) ->
         if String.equal description.Data_types.cstr_name "Stop" then
           stop_description := Some (description, node.exp_type)
     | _ -> ());
    Tast_iterator.default_iterator.expr self node
  in
  let pat : type k. _ -> k Typedtree.general_pattern -> unit = fun self node ->
    collect_pattern node;
    Tast_iterator.default_iterator.pat self node
  in
  let iterator = { Tast_iterator.default_iterator with expr = collect; pat } in
  iterator.structure iterator tree;
  let add_description, token_type =
    match !add_description with
    | Some value -> value
    | None -> failwith "fixture has no concrete Add pattern"
  in
  let _, stop_type =
    match !stop_description with
    | Some value -> value
    | None -> failwith "fixture has no concrete Stop constructor"
  in
  let list_type =
    match !list_type with Some typ -> typ | None -> failwith "missing concrete list pattern"
  in
  let switches = ref [] in
  walk
    (function Lambda.Lswitch (Lvar _, _, _) as node -> switches := node :: !switches | _ -> ())
    program.Lambda.code;
  let expression =
    match !switches with
    | [node] -> node
    | [] -> failwith "missing real ordinary Lambda switch"
    | _ -> failwith "fixture has ambiguous ordinary Lambda switches"
  in
  let sw, token_scrutinee =
    match expression with
    | Lambda.Lswitch (Lvar id, sw, _) -> sw, id
    | _ -> assert false
  in
  let constants, blocks, fallback =
    get "checked ordinary switch"
      (Contract.checked_switch t ~owner:cmi.Cmi_format.cmi_name
         ~scrutinee_type:token_type ~scrutinee:token_scrutinee expression)
  in
  assert (List.length constants = 1 && List.length blocks = 1);
  assert (Option.is_none fallback);
  let stop = Contract.branch_constructor (List.hd constants) in
  let add = Contract.branch_constructor (List.hd blocks) in
  assert (String.equal (Contract.constructor_name stop) "Stop");
  assert (String.equal (Contract.constructor_name add) "Add");
  assert (match Contract.constructor_representation stop with
      | Constant 0 -> true | Constant _ | Block _ -> false);
  assert (match Contract.constructor_representation add with
      | Block 0 -> true | Block _ | Constant _ -> false);
  assert (Contract.component_count add = 1);
  assert (get "Add/int value kind" (Contract.component_value_kind add 0) = Lambda.Pintval);
  reject "wrong component offset" (Contract.component_value_kind add 1);
  let real_add = get "source Add" (Contract.source_constructor t ~instance:token_type add_description) in
  assert (Types.Uid.equal (Contract.constructor_uid add) (Contract.constructor_uid real_add));
  (match sw.sw_names with
   | None -> failwith "ordinary Lambda switch has no declaration-name evidence"
   | Some names ->
       assert (Array.length names.consts = 1 && Array.length names.blocks = 1);
       assert (String.equal names.consts.(0).name "Stop");
       assert (String.equal names.blocks.(0).cstr_name.name "Add"));
  let wrong = Ident.create_local "wrong" in
  reject "wrong switch identity"
    (Contract.checked_switch t ~owner:cmi.cmi_name ~scrutinee_type:token_type
       ~scrutinee:wrong expression);
  let reject_names label names =
    reject label (Contract.switch t ~owner:cmi.cmi_name ~scrutinee_type:token_type
                    { sw with sw_names = names })
  in
  reject_names "wrong switch constant name"
    (match sw.sw_names with
     | None -> None
     | Some names ->
         let consts = Array.copy names.consts in
         consts.(0) <- { consts.(0) with name = "Not_stop" };
         Some { names with consts });
  reject_names "wrong switch block name"
    (match sw.sw_names with
     | None -> None
     | Some names ->
         let blocks = Array.copy names.blocks in
         blocks.(0) <- { blocks.(0) with cstr_name = { blocks.(0).cstr_name with name = "Not_add" } };
         Some { names with blocks });
  reject "wrong switch partition"
    (Contract.switch t ~owner:cmi.cmi_name ~scrutinee_type:token_type
       { sw with sw_numconsts = sw.sw_numconsts + 1 });
  reject "duplicate switch tag"
    (Contract.switch t ~owner:cmi.cmi_name ~scrutinee_type:token_type
       { sw with sw_consts = (0, Lambda.Lconst (Const_int (0, Pt_na))) :: sw.sw_consts });
  reject "unknown switch tag"
    (Contract.switch t ~owner:cmi.cmi_name ~scrutinee_type:token_type
       { sw with sw_blocks = (1, Lambda.Lconst (Const_int (0, Pt_na))) :: sw.sw_blocks });
  reject "source block is not a constant"
    (Contract.constant t ~owner:cmi.cmi_name ~typ:token_type ~ordinal:0
       ~info:(Pt_constructor { name = "Add"; const = 0; non_const = 1; attributes = [] }));
  let list_conditionals = ref 0 in
  let list_projections = ref 0 in
  walk
    (function
      | Lambda.Lifthenelse (Lvar id, nonempty, empty) as conditional ->
          let nil, cons =
            get "checked list conditional"
              (Contract.list_if t ~owner:cmi.cmi_name ~scrutinee_type:list_type
                 ~scrutinee:id conditional)
          in
          assert (Contract.branch_action cons == nonempty && Contract.branch_action nil == empty);
          assert (String.equal (Contract.constructor_name (Contract.branch_constructor nil)) "[]");
          assert (String.equal (Contract.constructor_name (Contract.branch_constructor cons)) "::");
          reject "wrong list identity"
            (Contract.list_if t ~owner:cmi.cmi_name ~scrutinee_type:list_type
               ~scrutinee:wrong conditional);
          reject "list conditional with non-list type"
            (Contract.list_if t ~owner:cmi.cmi_name ~scrutinee_type:token_type
               ~scrutinee:id conditional);
          let rec check_list_projection (expression : Lambda.lambda) =
            (match expression with
             | Lprim (Pfield (component, kind, mutability, Lambda.Fld_cons), [Lvar field_id], loc) as field ->
                 assert (Ident.same id field_id);
                 assert (component = 0 || component = 1);
                 let projection = get "checked list head/tail projection"
                     (Contract.project_field (Contract.branch_constructor cons)
                        ~scrutinee:id ~field:component ~metadata:Lambda.Fld_cons field) in
                 assert (Contract.projected_component projection = component);
                 assert (Contract.projected_kind projection = kind);
                 reject "wrong list projection metadata"
                   (Contract.project_field (Contract.branch_constructor cons)
                      ~scrutinee:id ~field:component ~metadata:Fld_variant field);
                 reject "wrong list projection mutability"
                   (Contract.project_field (Contract.branch_constructor cons)
                      ~scrutinee:id ~field:component ~metadata:Lambda.Fld_cons
                      (Lambda.Lprim (Pfield (component, kind, Mutable, Lambda.Fld_cons), [Lvar id], loc)));
                 reject "wrong list tail/head kind"
                   (Contract.project_field (Contract.branch_constructor cons)
                      ~scrutinee:id ~field:component ~metadata:Lambda.Fld_cons
                      (let wrong_kind = match kind with
                         | Lambda.Immediate -> Lambda.Pointer
                         | Lambda.Pointer -> Lambda.Immediate
                       in
                       Lambda.Lprim (Pfield (component, wrong_kind, mutability, Lambda.Fld_cons),
                                     [Lvar id], loc)));
                 incr list_projections
             | _ -> ());
            Lambda.iter_head_constructor check_list_projection expression
          in
          check_list_projection nonempty;
          incr list_conditionals
      | _ -> ())
    program.code;
  assert (!list_conditionals > 0 && !list_projections > 0);
  let fields = ref 0 in
  let binders = ref 0 in
  let rec walk_branch expression =
    (match expression with
     | Lambda.Lprim (Pfield (0, _, _, Lambda.Fld_variant), [Lvar identity], _) as field ->
         assert (Ident.same identity token_scrutinee);
         let projected = get "real Add projection"
             (Contract.project_field add ~scrutinee:token_scrutinee ~field:0
                ~metadata:Fld_variant field) in
         assert (Contract.projected_component projected = 0);
         assert (Contract.projected_kind projected = Immediate);
         assert (get "projection constructor UID"
                   (Ok (Types.Uid.equal (Contract.constructor_uid (Contract.projected_constructor projected))
                         (Contract.constructor_uid add))));
         incr fields;
         reject "wrong projection identity"
           (Contract.project_field add ~scrutinee:wrong ~field:0 ~metadata:Fld_variant field);
         reject "wrong projection offset"
           (Contract.project_field add ~scrutinee:token_scrutinee ~field:1 ~metadata:Fld_variant field);
         reject "wrong projection metadata"
           (Contract.project_field add ~scrutinee:token_scrutinee ~field:0 ~metadata:Fld_cons field);
         reject "alias is not direct source binding"
           (Contract.let_projection t add ~scrutinee:token_scrutinee ~field:0
              ~metadata:Fld_variant field)
     | Lambda.Llet (Alias, _, identity, _, body) as let_node ->
         (match Contract.let_projection t add ~scrutinee:token_scrutinee ~field:0
                  ~metadata:Fld_variant let_node with
          | Ok (binding, projected) ->
              assert (Contract.binding_component binding = 0);
              assert (Contract.projected_component projected = 0);
              assert (Contract.projected_kind projected = Immediate);
              let annotations = Melange_wasm_capture.local_pattern_annotations tree in
              let annotation =
                match List.find_opt (fun (annotation : Capture.pattern_annotation) ->
                    Ident.same annotation.identity (Contract.binder_identity binding)) annotations
                with
                | Some annotation -> annotation
                | None -> failwith "missing source annotation for Lambda binder"
              in
              assert (Types.eq_type (Contract.source_type binding) annotation.typ);
              assert (Contract.source_value_kind binding = annotation.value_kind);
              let corrupt_context =
                let local_declaration_uids =
                  List.concat_map (fun (item : Typedtree.structure_item) ->
                      match item.str_desc with
                      | Tstr_type (_, declarations) ->
                          List.map (fun (declaration : Typedtree.type_declaration) ->
                              declaration.typ_id, declaration.typ_type.type_uid) declarations
                      | _ -> []) tree.str_items
                in
                let local_pattern_annotations =
                  List.map (fun (candidate : Capture.pattern_annotation) ->
                      if Ident.same candidate.identity annotation.identity then
                        { candidate with typ = Ctype.newconstr Predef.path_bool [] }
                      else candidate) annotations
                in
                get "forged source binding context"
                  (Contract.of_typedtree ~module_name:cmi.Cmi_format.cmi_name
                     ~local_declaration_uids ~local_pattern_annotations
                     ~current:cmi ~dependencies:[] tree)
              in
              reject "source binder/component type mismatch"
                (Contract.let_projection corrupt_context add ~scrutinee:token_scrutinee
                   ~field:0 ~metadata:Fld_variant let_node);
              let rhs, actual_kind =
                match let_node with
                | Llet (_, kind, _, rhs, _) -> rhs, kind
                | _ -> assert false
              in
              assert (actual_kind = Lambda.Pgenval);
              let wrong_value = match let_node with
                | Lambda.Llet (_, kind, identity, _, body) -> Lambda.Llet (Strict, kind, identity, rhs, body)
                | _ -> assert false
              in
              reject "Strict is not a source alias" (Contract.let_projection t add
                  ~scrutinee:token_scrutinee ~field:0 ~metadata:Fld_variant wrong_value);
              reject "wrong binding owner" (Contract.let_projection t stop
                  ~scrutinee:token_scrutinee ~field:0 ~metadata:Fld_variant let_node);
              reject "wrong generated binding value kind"
                (Contract.let_projection t add ~scrutinee:token_scrutinee ~field:0
                   ~metadata:Fld_variant (Lambda.Llet (Lambda.Alias, Lambda.Pintval, identity, rhs, body)));
              incr binders
          | Error message ->
              (match let_node with
               | Lambda.Llet (_, _, _, Lambda.Lprim (Pfield (_, _, _, Fld_variant), _, _), _) ->
                   failwith ("source Add alias failed: " ^ message)
               | _ -> ()))
     | _ -> ());
    Lambda.iter_head_constructor walk_branch expression
  in
  List.iter (fun branch -> walk_branch (Contract.branch_action branch)) blocks;
  assert (!fields > 0 && !binders > 0);
  let constant_headers = ref 0 in
  let block_headers = ref 0 in
  let rec check_structured_constant = function
    | Lambda.Const_block
        (tag, (Lambda.Blk_constructor { name = "Add"; _ } as info), fields) ->
        let constructed = get "real constant block constructor"
            (Contract.constant_block t ~owner:cmi.cmi_name ~typ:token_type ~tag ~info
               ~field_count:(List.length fields)) in
        assert (Types.Uid.equal (Contract.constructor_uid constructed) (Contract.constructor_uid add));
        incr block_headers;
        reject "wrong constant block tag"
          (Contract.constant_block t ~owner:cmi.cmi_name ~typ:token_type ~tag:(tag + 1)
             ~info ~field_count:(List.length fields));
        reject "wrong constant block width"
          (Contract.constant_block t ~owner:cmi.cmi_name ~typ:token_type ~tag
             ~info ~field_count:(List.length fields + 1));
        (* Constructor constants are nested inside the surrounding list's
           [Const_block], not Lambda head-constructor children. *)
        List.iter check_structured_constant fields
    | Lambda.Const_block (_, _, fields) -> List.iter check_structured_constant fields
    | Lambda.Const_int _ | Lambda.Const_char _ | Lambda.Const_float _
    | Lambda.Const_int32 _ | Lambda.Const_int64 _ | Lambda.Const_nativeint _
    | Lambda.Const_float_array _ | Lambda.Const_immstring _ -> ()
  in
  walk
    (function
      | Lambda.Lconst (Const_int (ordinal, (Lambda.Pt_constructor { name = "Stop"; _ } as info))) as node ->
          let constructed = get "real immediate constructor"
              (Contract.constant t ~owner:cmi.cmi_name ~typ:stop_type ~ordinal ~info) in
          assert (Types.Uid.equal (Contract.constructor_uid constructed) (Contract.constructor_uid stop));
          incr constant_headers;
          reject "wrong immediate metadata"
            (Contract.constant t ~owner:cmi.cmi_name ~typ:stop_type ~ordinal ~info:Pt_na);
          reject "constant block is not an immediate"
            (Contract.constant_block t ~owner:cmi.cmi_name ~typ:stop_type ~tag:ordinal
               ~info:Blk_tuple ~field_count:0);
          reject "constant value is not a block"
            (Contract.block t ~owner:cmi.cmi_name ~typ:stop_type
               (Pmakeblock (0, Blk_constructor { name = "Stop"; num_nonconst = 1; attributes = [] },
                            Immutable, Some [])) ~field_count:0);
          ignore node
      | Lambda.Lconst constant -> check_structured_constant constant
      | Lambda.Lprim
          ((Pmakeblock (_, Blk_constructor { name = "Add"; _ }, _, shape) as primitive), fields, _) ->
          let constructed = get "real dynamic block constructor"
              (Contract.block t ~owner:cmi.cmi_name ~typ:token_type primitive
                 ~field_count:(List.length fields)) in
          assert (Types.Uid.equal (Contract.constructor_uid constructed) (Contract.constructor_uid add));
          incr block_headers;
          reject "wrong component shape"
            (Contract.block t ~owner:cmi.cmi_name ~typ:token_type
               (Pmakeblock (0, Blk_constructor { name = "Add"; num_nonconst = 1; attributes = [] },
                            Immutable, shape |> Option.map (fun _ -> [Lambda.Pgenval]))) ~field_count:1);
          reject "missing component shape"
            (Contract.block t ~owner:cmi.cmi_name ~typ:token_type
               (Pmakeblock (0, Blk_constructor { name = "Add"; num_nonconst = 1; attributes = [] },
                            Immutable, None)) ~field_count:1);
          reject "tuple is not variant evidence"
            (Contract.block t ~owner:cmi.cmi_name ~typ:token_type
               (Pmakeblock (0, Blk_tuple, Immutable, Some [Lambda.Pintval])) ~field_count:1);
          reject "wrong primitive for immediate constructor"
            (Contract.constant t ~owner:cmi.cmi_name ~typ:token_type ~ordinal:1 ~info:Pt_builtin_boolean)
      | _ -> ())
    program.code;
  assert (!constant_headers > 0 && !block_headers >= 2);
  ignore head_primitives;
  Printf.printf
    "Lambda probe: checked switch, %d list conditionals, %d list projections, %d direct projections, %d source alias lets, %d constructor blocks\n"
    !list_conditionals !list_projections !fields !binders !block_headers

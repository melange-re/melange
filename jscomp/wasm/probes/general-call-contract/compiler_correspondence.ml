(* Focused fixture assertions, not a general adapter. A name selects a unique
   Typedtree definition in the test. All Lambda joins use Ident.same. *)
open Melange_compiler_libs

let check ok message = if not ok then invalid_arg message

let one name = function
  | [ value ] -> value
  | _ -> invalid_arg ("missing or ambiguous " ^ name)

let ident = Ident.unique_name
let ids set = String.concat ";" (List.map ident (Ident.Set.elements set))

let source_binding (structure : Typedtree.structure) name =
  List.concat_map
    (fun item ->
      match item.Typedtree.str_desc with
      | Tstr_value (_, bindings) ->
          List.filter_map
            (fun (binding : Typedtree.value_binding) ->
              match binding.vb_pat.pat_desc with
              | Tpat_var (id, _, _) when String.equal (Ident.name id) name ->
                  Some (id, binding.vb_expr)
              | _ -> None)
            bindings
      | _ -> [])
    structure.str_items
  |> one ("source binding " ^ name)

let source_binders structure =
  let result = ref Ident.Set.empty in
  let iterator =
    {
      Tast_iterator.default_iterator with
      pat =
        (fun (type k) iter (p : k Typedtree.general_pattern) ->
          List.iter
            (fun (id, _, _, _) -> result := Ident.Set.add id !result)
            (Typedtree.pat_bound_idents_full p);
          Tast_iterator.default_iterator.pat iter p);
    }
  in
  iterator.structure iterator structure;
  !result

let visit_expr f expression =
  let iterator =
    {
      Tast_iterator.default_iterator with
      expr =
        (fun iter e ->
          f e;
          Tast_iterator.default_iterator.expr iter e);
    }
  in
  iterator.expr iterator expression

let nodes root =
  let result = ref [] in
  let rec visit node =
    result := node :: !result;
    Lambda.iter_head_constructor visit node
  in
  visit root;
  List.rev !result

let lambda_binders code =
  let add set id = Ident.Set.add id set in
  let add_params set params =
    List.fold_left (fun set (id, _) -> add set id) set params
  in
  List.fold_left
    (fun set -> function
      | Lambda.Llet (_, _, id, _, _)
      | Lmutlet (_, id, _, _)
      | Ltrywith (_, id, _)
      | Lfor (id, _, _, _, _) ->
          add set id
      | Lletrec (bindings, _) ->
          List.fold_left (fun set b -> add set b.Lambda.id) set bindings
      | Lfunction fn -> add_params set fn.params
      | Lstaticcatch (_, (_, params), _) -> add_params set params
      | _ -> set)
    Ident.Set.empty code

let lambda_binding code id =
  List.concat_map
    (function
      | Lambda.Llet (_, _, actual, rhs, _) when Ident.same actual id -> [ rhs ]
      | Lletrec (bindings, _) ->
          List.filter_map
            (fun b ->
              if Ident.same b.Lambda.id id then Some (Lambda.Lfunction b.def)
              else None)
            bindings
      | _ -> [])
    code
  |> one ("Lambda binding " ^ ident id)

let same_var id = function
  | Lambda.Lvar actual | Lmutvar actual -> Ident.same id actual
  | _ -> false

let label = function
  | Asttypes.Nolabel -> "_"
  | Labelled name -> "~" ^ name
  | Optional name -> "?" ^ name

let inspect_function phase source code name expected_labels =
  let id, expression = source_binding source name in
  let params =
    match expression.exp_desc with
    | Texp_function (params, Tfunction_body _) -> params
    | _ -> invalid_arg ("not a function: " ^ name)
  in
  let fn =
    match lambda_binding code id with
    | Lambda.Lfunction fn -> fn
    | _ -> invalid_arg ("not a Lambda function: " ^ name)
  in
  let labels = List.map (fun p -> label p.Typedtree.fp_arg_label) params in
  check (labels = expected_labels) ("unexpected source labels: " ^ name);
  check
    (List.equal Ident.same
       (List.map (fun p -> p.Typedtree.fp_param) params)
       (List.map fst fn.params))
    ("wrong ordered parameter identities: " ^ name);
  Printf.printf "FUNCTION phase=%s id=%s params=%d labels=%s identities=%s\n%!"
    phase (ident id) (List.length params) (String.concat "," labels)
    (String.concat ";" (List.map (fun (p, _) -> ident p) fn.params));
  (params, fn.body)

let inspect_application phase source code name callee width =
  let id, expr = source_binding source name in
  let target, _ = source_binding source callee in
  let labels =
    match expr.exp_desc with
    | Texp_apply ({ exp_desc = Texp_ident (Path.Pident actual, _, _); _ }, args)
      when Ident.same actual target ->
        List.map (fun (l, _) -> label l) args
    | _ -> invalid_arg ("wrong Typedtree application: " ^ name)
  in
  let args =
    match lambda_binding code id with
    | Lambda.Lapply a when same_var target a.ap_func -> a.ap_args
    | _ -> invalid_arg ("wrong Lambda application: " ^ name)
  in
  check
    (List.length labels = width && List.length args = width)
    ("call width: " ^ name);
  Printf.printf "APPLICATION phase=%s name=%s target=%s labels=%s width=%d\n%!"
    phase name (ident target) (String.concat "," labels) width

(* The compiler can insert [Arg None], which is distinct from [Omitted]
   (the slot is abstracted over). Check the actual constructor UID, not the
   printed name, expression type wrapper, Lambda integer or block tag. *)
let inspect_option source name expected =
  let _, expr = source_binding source name in
  let state =
    match expr.exp_desc with
    | Texp_apply (_, arguments) ->
        List.filter_map
          (function
            | Asttypes.Optional _, Typedtree.Omitted () -> Some "pending"
            | Asttypes.Optional _, Typedtree.Arg (value : Typedtree.expression)
              -> (
                let predef desc id =
                  Types.Uid.equal desc.Data_types.cstr_uid
                    (Types.Uid.of_predef_id id)
                in
                match value.exp_desc with
                | Texp_construct (_, desc, [])
                  when predef desc Predef.ident_none ->
                    Some "none"
                | Texp_construct (_, desc, [ _ ])
                  when predef desc Predef.ident_some ->
                    Some "some"
                | _ -> invalid_arg ("not an option constructor: " ^ name))
            | _ -> None)
          arguments
        |> one ("typed optional field " ^ name)
    | _ -> invalid_arg ("not an application: " ^ name)
  in
  check (state = expected) ("incorrect typed option state: " ^ name);
  Printf.printf "TYPED_OPTION name=%s state=%s\n%!" name state

let inspect_default phase source code name captures =
  let params, body =
    inspect_function phase source code name [ "_"; "?increment"; "_" ]
  in
  match params with
  | [
   first;
   {
     fp_kind =
       Tparam_optional_default
         ({ pat_desc = Tpat_var (binder, _, _); _ }, expression);
     fp_param = runtime;
     _;
   };
   _;
  ] ->
      check
        (not (Ident.same binder runtime))
        "runtime option confused with its source binder";
      (* These two fixtures have no local bindings inside the default expression.
         Keep each occurrence in visit order; do not invent IDs for expressions. *)
      let uses = ref [] in
      visit_expr
        (fun e ->
          match e.exp_desc with
          | Texp_ident (Path.Pident id, _, _) -> uses := id :: !uses
          | _ -> ())
        expression;
      let expected =
        List.map (fun n -> fst (source_binding source n)) captures
        @ [ first.fp_param ]
      in
      check
        (List.equal Ident.same (List.rev !uses) expected)
        "wrong typed default dependencies";
      let rhs = lambda_binding (nodes body) binder in
      let references = nodes rhs in
      List.iter
        (fun id ->
          check
            (List.exists (same_var id) references)
            ("missing default operand: " ^ ident id))
        (runtime :: expected);
      Printf.printf
        "SOURCE_DEFAULT phase=%s name=%s runtime=%s binder=%s location=%d:%d \
         dependencies=%s\n\
         %!"
        phase name (ident runtime) (ident binder)
        expression.exp_loc.loc_start.pos_lnum
        (expression.exp_loc.loc_start.pos_cnum
       - expression.exp_loc.loc_start.pos_bol)
        (String.concat ";" (List.map ident expected))
  | _ -> invalid_arg ("expected an exact optional default: " ^ name)

let check_write body id =
  check
    (List.exists
       (function
         | Lambda.Lprim (Psetfield _, cell :: _, _) -> same_var id cell
         | _ -> false)
       (nodes body))
    ("no write to " ^ ident id)

let inspect_ordinary phase source code =
  let fn = inspect_function phase source code in
  let call = inspect_application phase source code in
  ignore (fn "ordinary" [ "_"; "_"; "_" ]);
  ignore (fn "curried" [ "_" ]);
  ignore (fn "labelled" [ "~first"; "~second"; "_" ]);
  ignore (fn "return_closure" [ "_" ]);
  ignore (fn "zero" [ "_" ]);
  call "direct" "ordinary" 3;
  call "overapplied" "curried" 4;
  call "returned" "curried" 3;
  call "label_reverse" "labelled" 3;
  let _, recurse = fn "recurse" [ "_" ] in
  let self, expr = source_binding source "recurse" in
  let branches = ref 0 in
  visit_expr
    (fun e ->
      match e.exp_desc with Texp_ifthenelse _ -> incr branches | _ -> ())
    expr;
  let body = nodes recurse in
  let count predicate = List.length (List.filter predicate body) in
  let calls =
    count (function Lambda.Lapply a -> same_var self a.ap_func | _ -> false)
  in
  let conditions =
    count (function Lambda.Lifthenelse _ -> true | _ -> false)
  in
  check
    (!branches = 2 && conditions = !branches && calls = 1)
    "recursive branches or self call";
  Printf.printf
    "RECURSION phase=%s self-calls=%d lambda-branches=%d source-branches=%d\n%!"
    phase calls conditions !branches;
  let _, capture_body = fn "mutable_capture" [ "_"; "_" ] in
  let _, expr = source_binding source "mutable_capture" in
  let counter =
    match expr.exp_desc with
    | Texp_function
        (_, Tfunction_body { exp_desc = Texp_let (_, [ binding ], _); _ }) -> (
        match binding.vb_pat.pat_desc with
        | Tpat_var (id, _, _) -> id
        | _ -> invalid_arg "counter")
    | _ -> invalid_arg "missing mutable capture"
  in
  let nested =
    match capture_body with
    | Lambda.Llet (_, _, id, _, Lfunction nested) when Ident.same id counter ->
        nested.body
    | _ -> invalid_arg "counter not captured by residual function"
  in
  check_write nested counter;
  let params, write = fn "write_mutable" [ "_" ] in
  let cell = (one "mutable argument" params).fp_param in
  check_write write cell;
  Printf.printf "CAPTURE phase=%s counter-write=%s argument-write=%s\n%!" phase
    (ident counter) (ident cell)

let inspect phase filename source root =
  let code = nodes root in
  let typed = source_binders source and lowered = lambda_binders code in
  let missing = Ident.Set.diff typed lowered in
  Printf.printf "IDENTITY phase=%s source=%d lambda=%d missing=[%s]\n%!" phase
    (Ident.Set.cardinal typed)
    (Ident.Set.cardinal lowered)
    (ids missing);
  check (Ident.Set.is_empty missing) "source binder absent from Lambda";
  let call = inspect_application phase source code in
  match Filename.basename filename with
  | "arity17.ml" ->
      ignore
        (inspect_function phase source code "arity17"
           (List.init 17 (fun _ -> "_")));
      call "result" "arity17" 17
  | "ordinary_calls.ml" -> inspect_ordinary phase source code
  | "source_default.ml" ->
      if phase = "raw" then begin
        List.iter
          (fun n -> inspect_option source n "none")
          [
            "omitted";
            "capture_omitted";
            "absent_value";
            "absent_omitted";
            "label_omitted";
          ];
        List.iter
          (fun n -> inspect_option source n "some")
          [
            "present";
            "capture_present";
            "absent_supplied";
            "label_delivered";
            "label_call";
          ];
        inspect_option source "label_waiting" "pending"
      end;
      inspect_default phase source code "optional_default" [];
      inspect_default phase source code "capture_default"
        [ "defaults"; "capture" ];
      List.iter
        (fun name -> call name "optional_default" 3)
        [ "present"; "omitted" ];
      List.iter
        (fun name -> call name "capture_default" 3)
        [ "capture_present"; "capture_omitted" ];
      call "absent_value" "optional_absent" 2;
      call "label_stage" "labelled_optional" 1;
      call "label_call" "label_stage" 2
  | _ -> invalid_arg "unrecognized fixture"

let () =
  if Array.length Sys.argv <> 3 then
    invalid_arg "compiler_correspondence input.ml melange-stdlib-dir";
  let filename = Sys.argv.(1) and stdlib = Sys.argv.(2) in
  check
    (Sys.file_exists (Filename.concat stdlib "stdlib.cmi"))
    "missing Melange stdlib.cmi";
  Melangelib.Initialization.Global.run ();
  Melangelib.Lam_compile_env.reset ();
  Clflags.include_dirs := [ stdlib ];
  Location.input_name := filename;
  Clflags.binary_annotations := false;
  Clflags.dont_write_files := true;
  Melangelib.Initialization.Perfile.init_path ();
  let env = Melangelib.Initialization.Perfile.initial_env () in
  let ast =
    In_channel.with_open_bin filename (fun input ->
        let lexbuf = Lexing.from_channel input in
        Location.init lexbuf filename;
        Parse.implementation lexbuf)
  in
  let info =
    Unit_info.make ~check_modname:false ~source_file:filename Impl
      (Filename.remove_extension filename)
  in
  Env.set_current_unit info;
  let Typedtree.{ structure; coercion; _ } =
    Typemod.type_implementation info env ast
  in
  ignore (Melangelib.Mel_ast_invariant.check_typed_structure structure);
  let name =
    String.capitalize_ascii
      (Filename.remove_extension (Filename.basename filename))
  in
  let program = Translmod.transl_implementation name (structure, coercion) in
  inspect "raw" filename structure program.code;
  let simplified = Melangelib.Lambda_simplif.simplify_lambda program.code in
  inspect "after-Tmc" filename structure simplified;
  Gc.full_major ();
  Printf.printf "OBSERVER_NOT_WASM fixture=%s raw-and-after-Tmc=ok\n%!" filename

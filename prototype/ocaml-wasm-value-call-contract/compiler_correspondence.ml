(* Compiler-backed observation, not a syntax scanner or emitter substitute. *)
module String_map = Map.Make (String)


let source_bindings = ref Ident.Set.empty
let source_types : Types.type_expr String_map.t ref = ref String_map.empty
let lambda_bindings = ref Ident.Set.empty
let lambda_bindings_after_tmc = ref Ident.Set.empty
let lambda_uses = ref Ident.Set.empty
let functions = ref 0
let switches = ref 0
let handlers = ref 0
let functors = ref 0
let parameter_tables = ref []
let calls = Hashtbl.create 23
let full = ref false
let ident id = Format.asprintf "%a" Ident.print id
let stamp = Ident.unique_name
let print_ids prefix ids =
  Printf.printf "%s [%s]\n" prefix (String.concat "; " (List.map ident ids))

let label (l : Asttypes.arg_label) =
  match l with
  | Asttypes.Nolabel -> "Nolabel"
  | Asttypes.Labelled s -> "Labelled(" ^ s ^ ")"
  | Asttypes.Optional s -> "Optional(" ^ s ^ ")"

let source_pattern p =
  match p.Typedtree.pat_desc with
  | Typedtree.Tpat_var (id, _, _) -> ident id
  | Typedtree.Tpat_alias (_, id, _, _, _) -> ident id ^ "/alias"
  | Typedtree.Tpat_any -> "wildcard"
  | Typedtree.Tpat_constant _ -> "constant"
  | Typedtree.Tpat_construct (path, _, _, _) -> String.concat "." (Longident.flatten path.txt)
  | Typedtree.Tpat_lazy _ -> "lazy-pattern"
  | Typedtree.Tpat_variant (name, _, _) -> "`" ^ name
  | Typedtree.Tpat_tuple _ -> "tuple"
  | Typedtree.Tpat_record _ -> "record"
  | Typedtree.Tpat_array _ -> "array-pattern"
  | Typedtree.Tpat_or _ -> "or-pattern"

let print_source_type : type k. k Typedtree.general_pattern -> unit = fun source ->
  List.iter (fun (id, _, _, _) ->
      source_types := String_map.add (stamp id)
          source.Typedtree.pat_type !source_types)
    (Typedtree.pat_bound_idents_full source)

let or_binders : type k. k Typedtree.general_pattern -> Ident.Set.t = fun p ->
  List.fold_left (fun set (id, _, _, _) -> Ident.Set.add id set) Ident.Set.empty
    (Typedtree.pat_bound_idents_full p)

let rec expression_observer observer e =
  let observe_parameter (p : Typedtree.function_param) =
    let description = match p.fp_kind with
      | Typedtree.Tparam_pat pat ->
          "pattern=" ^ source_pattern pat
      | Typedtree.Tparam_optional_default (pat, default) ->
          "optional-pattern=" ^ source_pattern pat ^ ";default-type="
          ^ Format.asprintf "%a" Printtyp.type_expr default.Typedtree.exp_type
    in
    Printf.printf "PARAM_SOURCE runtime=%s label=%s %s\n"
      (stamp p.fp_param) (label p.fp_arg_label) description
  in
  let () = match e.Typedtree.exp_desc with
    | Typedtree.Texp_function (params, _) ->
        List.iter observe_parameter params
    | Typedtree.Texp_apply (_, args) ->
        List.iter
          (fun (l, _) -> Printf.printf "APPLY_ARG label=%s\n" (label l))
          args
    | _ -> ()
  in
  Tast_iterator.default_iterator.expr observer e

and pattern_observer : type k. _ -> k Typedtree.general_pattern -> unit = fun observer p ->
  (match p.pat_desc with
   | Typedtree.Tpat_value value ->
       let pat = (value :> Typedtree.value Typedtree.general_pattern) in
       source_bindings := List.fold_left (fun set (id, _, _, _) ->
           print_source_type pat; Ident.Set.add id set) !source_bindings
           (Typedtree.pat_bound_idents_full pat)
   | Typedtree.Tpat_exception value ->
       source_bindings := List.fold_left (fun set (id, _, _, _) ->
           print_source_type value; Ident.Set.add id set) !source_bindings
           (Typedtree.pat_bound_idents_full value)
   | Typedtree.Tpat_any | Typedtree.Tpat_constant _ | Typedtree.Tpat_construct _
   | Typedtree.Tpat_variant _ | Typedtree.Tpat_alias _ | Typedtree.Tpat_or _
   | Typedtree.Tpat_var _ | Typedtree.Tpat_tuple _ | Typedtree.Tpat_record _
   | Typedtree.Tpat_array _ | Typedtree.Tpat_lazy _ ->
       source_bindings := List.fold_left (fun set (id, _, _, _) ->
           print_source_type p; Ident.Set.add id set) !source_bindings
           (Typedtree.pat_bound_idents_full p));
  (match p.pat_desc with
   | Typedtree.Tpat_construct (path, (cstr : Data_types.constructor_description), args, local_types) ->
       Printf.printf "CONSTRUCTOR path=%s uid=%s res=%s args=%d constants=%d blocks=%d local-types=%d\n"
         (String.concat "." (Longident.flatten path.txt))
         (Format.asprintf "%a" Types.Uid.print cstr.cstr_uid)
         (Path.name (Data_types.cstr_res_type_path cstr)) (List.length args)
         cstr.cstr_consts cstr.cstr_nonconsts
         (match local_types with None -> 0 | Some (ids, _) -> List.length ids)
   | Typedtree.Tpat_variant (name, arg, _row) ->
       Printf.printf "POLY_VARIANT label=%s payload=%b row-reference=present\n"
         name (Option.is_some arg)
   | Typedtree.Tpat_alias (_, id, _, _, _) -> Printf.printf "ALIAS binding=%s\n" (ident id)
   | Typedtree.Tpat_or (a, b, _) ->
       Printf.printf "OR_BINDERS left=%s right=%s exact-sets-equal=%b\n"
         (String.concat ";" (List.map ident (Ident.Set.elements (or_binders a))))
         (String.concat ";" (List.map ident (Ident.Set.elements (or_binders b))))
         (Ident.Set.equal (or_binders a) (or_binders b))
   | Typedtree.Tpat_var (id, _, _) -> Printf.printf "VAR binding=%s\n" (ident id)
   | Typedtree.Tpat_value _ | Typedtree.Tpat_exception _ | Typedtree.Tpat_any
   | Typedtree.Tpat_constant _ | Typedtree.Tpat_tuple _ | Typedtree.Tpat_array _
   | Typedtree.Tpat_lazy _ | Typedtree.Tpat_record _ -> ());
  Tast_iterator.default_iterator.pat observer p

and case_observer : type k. _ -> k Typedtree.case -> unit = fun observer c ->
  Printf.printf "CASE guard=%b\n" (Option.is_some c.Typedtree.c_guard);
  Tast_iterator.default_iterator.case observer c

and observer = {
  Tast_iterator.default_iterator with expr = expression_observer;
  pat = pattern_observer; case = case_observer;
}

let rec lambda_observer (lam : Lambda.lambda) =
  match lam with
  | Lvar id | Lmutvar id -> lambda_uses := Ident.Set.add id !lambda_uses
  | Lconst _ -> ()
  | Llet (_, _, id, rhs, body) ->
      Printf.printf "LLET %s\n" (ident id);
      lambda_bindings := Ident.Set.add id !lambda_bindings;
      lambda_observer rhs; lambda_observer body
  | Lmutlet (_, id, rhs, body) ->
      Printf.printf "LMUTLET %s\n" (ident id);
      lambda_bindings := Ident.Set.add id !lambda_bindings;
      lambda_observer rhs; lambda_observer body
  | Lletrec (bindings, body) ->
      List.iter (fun { Lambda.id; def } ->
          Printf.printf "LLETREC %s\n" (ident id);
          lambda_bindings := Ident.Set.add id !lambda_bindings;
          lambda_observer (Lfunction def)) bindings;
      lambda_observer body
  | Lfunction fn ->
      incr functions;
      if fn.attr.is_a_functor then incr functors;
      print_ids "LFUNCTION parameters" (List.map fst fn.params);
      Printf.printf "LFUNCTION kind=%s functor=%b fuse=%b\n"
        (match fn.kind with Lambda.Curried -> "Curried" | Lambda.Tupled -> "Tupled")
        fn.attr.is_a_functor fn.attr.may_fuse_arity;
      let parameter_table = List.map (fun (id, _) ->
          lambda_bindings := Ident.Set.add id !lambda_bindings;
          match String_map.find_opt (stamp id) !source_types with
          | Some ty -> id, ident id, `Source (Format.asprintf "%a" Printtyp.type_expr ty)
          | None -> id, ident id, `Fresh) fn.params in
      parameter_tables := parameter_table :: !parameter_tables;
      List.iter (fun (id, source_name, source) ->
          Printf.printf "LAMBDA_PARAM stamp=%s name=%s source=%s\n"
            (stamp id) source_name
            (match source with `Source text -> text | `Fresh -> "COMPILER-FRESH"))
        parameter_table;
      lambda_observer fn.body
  | Lapply { ap_func; ap_args; ap_tailcall; _ } ->
      let n = List.length ap_args in
      Hashtbl.replace calls n (Option.value (Hashtbl.find_opt calls n) ~default:0 + 1);
      Printf.printf "LAPPLY arguments=%d tail=%s\n" n
        (match ap_tailcall with Lambda.Default_tailcall -> "default"
                              | Lambda.Tailcall_expectation b -> "expected=" ^ string_of_bool b);
      lambda_observer ap_func; List.iter lambda_observer ap_args
  | Lswitch (arg, sw, _) ->
      incr switches;
      Printf.printf "LSWITCH constants=%d blocks=%d declared-constant-count=%d declared-block-count=%d\n"
        (List.length sw.sw_consts) (List.length sw.sw_blocks) sw.sw_numconsts sw.sw_numblocks;
      Printf.printf "LSWITCH immediate-tags=[%s] block-tags=[%s]\n"
        (String.concat ";" (List.map (fun (tag, _) -> string_of_int tag) sw.sw_consts))
        (String.concat ";" (List.map (fun (tag, _) -> string_of_int tag) sw.sw_blocks));
      lambda_observer arg;
      List.iter (fun (_, body) -> lambda_observer body) sw.sw_consts;
      List.iter (fun (_, body) -> lambda_observer body) sw.sw_blocks;
      Option.iter lambda_observer sw.sw_failaction
  | Lstaticcatch (body, (label, params), handler) ->
      incr handlers;
      Printf.printf "LSTATICCATCH label=%d binder-count=%d\n" label (List.length params);
      print_ids "LSTATICCATCH binders" (List.map fst params);
      List.iter (fun (id, _) -> lambda_bindings := Ident.Set.add id !lambda_bindings) params;
      lambda_observer body; lambda_observer handler
  | Lstaticraise (label, args) ->
      Printf.printf "LSTATICRAISE label=%d argument-count=%d\n" label (List.length args);
      List.iter lambda_observer args
  | Lprim (_, args, _) -> List.iter lambda_observer args
  | Lstringswitch (arg, cases, default, _) ->
      lambda_observer arg; List.iter (fun (_, body) -> lambda_observer body) cases;
      Option.iter lambda_observer default
  | Lifthenelse (a, b, c) -> lambda_observer a; lambda_observer b; lambda_observer c
  | Lsequence (a, b) -> lambda_observer a; lambda_observer b
  | Lwhile (a, b) -> lambda_observer a; lambda_observer b
  | Lfor (id, a, b, _, body) ->
      lambda_bindings := Ident.Set.add id !lambda_bindings;
      lambda_observer a; lambda_observer b; lambda_observer body
  | Lassign (id, rhs) -> lambda_uses := Ident.Set.add id !lambda_uses; lambda_observer rhs
  | Ltrywith (body, id, handler) ->
      lambda_bindings := Ident.Set.add id !lambda_bindings;
      lambda_observer body; lambda_observer handler
  | Lsend (_, meth, receiver, args, _) ->
      lambda_observer meth; lambda_observer receiver; List.iter lambda_observer args
  | Levent (body, _) -> lambda_observer body
  | Lifused (id, body) -> lambda_uses := Ident.Set.add id !lambda_uses; lambda_observer body

let reset_phase () =
  functions := 0; switches := 0; handlers := 0;
  functors := 0; Hashtbl.reset calls; parameter_tables := []

let identity_summary phase source raw =
  let shared = Ident.Set.inter source raw in
  Printf.printf "IDENTITY phase=%s source=%d lambda=%d shared=%d source-missing=%d\n"
    phase (Ident.Set.cardinal source) (Ident.Set.cardinal raw) (Ident.Set.cardinal shared)
    (Ident.Set.cardinal (Ident.Set.diff source raw));
  print_ids ("IDENTITY source-not-bound-in-Lambda phase=" ^ phase)
    (Ident.Set.elements (Ident.Set.diff source raw));
  print_ids ("IDENTITY source-binders-preserved phase=" ^ phase) (Ident.Set.elements shared);
  print_ids ("IDENTITY compiler-fresh-binders phase=" ^ phase)
    (Ident.Set.elements (Ident.Set.diff raw source));
  Printf.printf "PARAM_TABLES phase=%s functions=%d\n" phase (List.length !parameter_tables);
  Hashtbl.to_seq_keys calls |> List.of_seq |> List.sort compare
  |> List.iter (fun n -> Printf.printf "CALL phase=%s arity=%d count=%d\n"
                    phase n (Hashtbl.find calls n));
  Printf.printf "FORMS phase=%s functions=%d functors=%d switches=%d static-handlers=%d\n"
    phase !functions !functors !switches !handlers

let source_binding name (structure : Typedtree.structure) =
  let found = ref None in
  List.iter (fun item ->
      match item.Typedtree.str_desc with
      | Typedtree.Tstr_value (_, bindings) ->
          List.iter (fun binding ->
              match binding.Typedtree.vb_pat.pat_desc with
              | Typedtree.Tpat_var (id, _, _) when String.equal (Ident.name id) name ->
                  if !found <> None then
                    invalid_arg ("duplicate fixture binding: " ^ name);
                  found := Some (id, binding.vb_expr)
              | _ -> ()) bindings
      | _ -> ()) structure.str_items;
  match !found with Some value -> value | None -> invalid_arg ("missing fixture function: " ^ name)

(* Named, fixture-specific observations, not a general name-based adapter. *)
let constructors name expr =
  let found = ref [] in
  let observer = { Tast_iterator.default_iterator with
      pat = (fun (type k) observer (pattern : k Typedtree.general_pattern) ->
          (match pattern.Typedtree.pat_desc with
           | Typedtree.Tpat_construct (_, description, _, locals) ->
               found := (description, locals) :: !found
           | _ -> ());
          Tast_iterator.default_iterator.pat observer pattern) } in
  observer.expr observer expr;
  List.sort (fun (left, _) (right, _) ->
      match left.Data_types.cstr_tag, right.Data_types.cstr_tag with
      | Data_types.Cstr_constant a, Data_types.Cstr_constant b -> Int.compare a b
      | Data_types.Cstr_block a, Data_types.Cstr_block b -> Int.compare a b
      | Data_types.Cstr_constant _, _ -> -1
      | _, Data_types.Cstr_constant _ -> 1
      | _ -> 0) !found

let source_switches description =
  List.filter_map (fun ((d : Data_types.constructor_description), _) ->
      match d.cstr_tag with
      | Data_types.Cstr_constant tag -> Some (`Constant, tag)
      | Data_types.Cstr_block tag -> Some (`Block, tag)
      | Data_types.Cstr_unboxed | Data_types.Cstr_extension _ -> None) description

let source_constructor_uses name structure =
  let _, expr = source_binding name structure in
  constructors name expr

let rec lambda_union functions =
  match functions with
  | [] -> []
  | item :: rest -> item @ lambda_union rest

let rec lambda_nodes expression =
  expression ::
  (match expression with
   | Lambda.Lconst _ | Lambda.Lvar _ | Lambda.Lmutvar _ -> []
   | Lambda.Lapply { ap_func; ap_args; _ } -> lambda_union (List.map lambda_nodes (ap_func :: ap_args))
   | Lambda.Lfunction definition -> lambda_nodes definition.body
   | Lambda.Llet (_, _, _, rhs, body) | Lambda.Lmutlet (_, _, rhs, body) ->
       lambda_union (List.map lambda_nodes [rhs; body])
   | Lambda.Lletrec (bindings, body) ->
       lambda_union (List.map (fun item -> lambda_nodes (Lambda.Lfunction item.Lambda.def)) bindings)
       @ lambda_nodes body
   | Lambda.Lprim (_, args, _) | Lambda.Lstaticraise (_, args) ->
       lambda_union (List.map lambda_nodes args)
   | Lambda.Lswitch (arg, switch, _) ->
       lambda_nodes arg @ lambda_union (List.map (fun (_, body) -> lambda_nodes body) switch.sw_consts)
       @ lambda_union (List.map (fun (_, body) -> lambda_nodes body) switch.sw_blocks)
       @ (match switch.sw_failaction with None -> [] | Some body -> lambda_nodes body)
   | Lambda.Lstringswitch (arg, cases, default, _) ->
       lambda_nodes arg @ lambda_union (List.map (fun (_, body) -> lambda_nodes body) cases)
       @ (match default with None -> [] | Some body -> lambda_nodes body)
   | Lambda.Lstaticcatch (body, _, handler) | Lambda.Ltrywith (body, _, handler) ->
       lambda_nodes body @ lambda_nodes handler
   | Lambda.Lifthenelse (a, b, c) -> lambda_union (List.map lambda_nodes [a; b; c])
   | Lambda.Lsequence (a, b) | Lambda.Lwhile (a, b) -> lambda_nodes a @ lambda_nodes b
   | Lambda.Lfor (_, start, finish, _, body) -> lambda_union (List.map lambda_nodes [start; finish; body])
   | Lambda.Lassign (_, rhs) -> lambda_nodes rhs
   | Lambda.Lsend (_, method_, receiver, args, _) ->
       lambda_union (List.map lambda_nodes (method_ :: receiver :: args))
   | Lambda.Levent (body, _) | Lambda.Lifused (_, body) -> lambda_nodes body)

let fixture_lambda name root =
  match List.find_opt (function
      | Lambda.Llet (_, _, id, Lambda.Lfunction _, _) when String.equal (Ident.name id) name -> true
      | _ -> false) (lambda_nodes root) with
  | Some (Lambda.Llet (_, _, _, Lambda.Lfunction definition, _)) -> definition
  | _ -> invalid_arg ("missing raw Lambda function: " ^ name)

let audit check phase message =
  if not check then invalid_arg ("correspondence " ^ phase ^ ": " ^ message)

let audit_switch phase structure root name =
  let described = source_constructor_uses name structure in
  let source = source_switches described in
  List.iter (fun ((description : Data_types.constructor_description), locals) ->
      Printf.printf "SOURCE_CASE function=%s phase=%s constructor=%s uid=%s result=%s constants=%d blocks=%d local-types=%d\n"
        name phase description.cstr_name
        (Format.asprintf "%a" Types.Uid.print description.cstr_uid)
        (Path.name (Data_types.cstr_res_type_path description))
        description.cstr_consts description.cstr_nonconsts
        (match locals with None -> 0 | Some (ids, _) -> List.length ids)) described;
  let observed = ref [] in
  List.iter (function
      | Lambda.Lswitch (_, switch, _) ->
          List.iter (fun (tag, _) -> observed := (`Constant, tag) :: !observed) switch.sw_consts;
          List.iter (fun (tag, _) -> observed := (`Block, tag) :: !observed) switch.sw_blocks
      | _ -> ()) (lambda_nodes (Lambda.Lfunction (fixture_lambda name root)));
  let observed = List.sort compare !observed in
  let source = List.sort compare source in
  Printf.printf "CHECK phase=%s constructor-switch function=%s source-tags=%d lambda-tags=%d equal=%b\n"
    phase name (List.length source) (List.length observed) (source = observed);
  audit (source = observed) phase ("source constructor set differs for " ^ name);
  let kind, tags = match name with
    | "ordinary_dispatch" -> "ordinary-immediate-and-block", ([0], [0; 1])
    | "gadt_dispatch" -> "ordinary-GADT-block-dispatch", ([], [0; 1; 2])
    | _ -> invalid_arg "unknown switch fixture"
  in
  let constants = List.filter_map (fun (k, tag) -> if k = `Constant then Some tag else None) source
  and blocks = List.filter_map (fun (k, tag) -> if k = `Block then Some tag else None) source in
  audit ((constants, blocks) = tags) phase (kind ^ " unexpected tag partition")

let audit_aliases phase structure root name =
  let _, expression = source_binding name structure in
  let names = ref [] and equal = ref [] in
  let observer = { Tast_iterator.default_iterator with
      pat = (fun (type k) observer (pattern : k Typedtree.general_pattern) ->
          (match pattern.Typedtree.pat_desc with
           | Typedtree.Tpat_or (left, right, _) ->
               let lift pat = Typedtree.pat_bound_idents_full pat in
               let l, r = lift left, lift right in
               let lnames = List.map (fun (id, _, _, _) -> Ident.name id) l in
               let rnames = List.map (fun (id, _, _, _) -> Ident.name id) r in
               let same = Ident.Set.equal
                   (List.fold_left (fun set (id, _, _, _) -> Ident.Set.add id set) Ident.Set.empty l)
                   (List.fold_left (fun set (id, _, _, _) -> Ident.Set.add id set) Ident.Set.empty r)
               in
               names := lnames @ rnames @ !names;
               equal := same :: !equal;
               Printf.printf "CHECK phase=%s OR-arm-binders left=[%s] right=[%s] exact-identities=%b\n"
                 phase (String.concat ";" lnames) (String.concat ";" rnames) same
           | Typedtree.Tpat_alias (_, id, _, _, _) ->
               names := Ident.name id :: !names;
               Printf.printf "CHECK phase=%s source-alias=%s\n" phase (ident id)
           | _ -> ());
          Tast_iterator.default_iterator.pat observer pattern) } in
  observer.expr observer expression;
  audit (List.for_all Fun.id !equal && List.mem "shared" !names)
    phase "OR arms must have equal symbol bindings, with shared alias";
  let nodes = lambda_nodes (Lambda.Lfunction (fixture_lambda name root)) in
  let is_source_alias id = List.mem (Ident.name id) ["shared"; "first_alias"; "second_alias"] in
  let expected = Ident.Set.filter is_source_alias !source_bindings in
  let occurs id = List.exists (function
      | Lambda.Lvar candidate | Lambda.Lmutvar candidate
      | Lambda.Llet (_, _, candidate, _, _) | Lambda.Lmutlet (_, candidate, _, _)
      | Lambda.Lassign (candidate, _) | Lambda.Lifused (candidate, _)
      | Lambda.Lfor (candidate, _, _, _, _) | Lambda.Ltrywith (_, candidate, _) -> Ident.same id candidate
      | _ -> false) nodes in
  let preserved = List.filter (fun node ->
      match node with
      | Lambda.Llet (_, _, id, _, _) when String.equal (Ident.name id) "shared"
                                     || String.equal (Ident.name id) "first_alias"
                                     || String.equal (Ident.name id) "second_alias" -> true
      | _ -> false) nodes in
  audit (Ident.Set.cardinal expected = 3 && Ident.Set.for_all occurs expected)
    phase "typed OR/alias binder identities must reach Lambda";
  audit (preserved <> []) phase "alias evidence absent before matching";
  let catches = List.filter_map (function
      | Lambda.Lstaticcatch (_, (label, _), _) -> Some label | _ -> None)
      (lambda_nodes (Lambda.Lfunction (fixture_lambda name root))) in
  Printf.printf "CHECK phase=%s or-alias-guard static-handlers=%d ordinary-length-check=no-production-claim\n"
    phase (List.length catches);
  audit (catches <> []) phase "no concrete matching static handler"

let optional_default_phase phase structure root name =
  let _, expr = source_binding name structure in
  match expr.Typedtree.exp_desc, fixture_lambda name root with
  | Typedtree.Texp_function (source_parameters, Typedtree.Tfunction_body _), lambda ->
      let source_outer = List.map (fun parameter ->
          match parameter.Typedtree.fp_kind with
          | Typedtree.Tparam_pat p when p.pat_desc = Typedtree.Tpat_any -> None
          | Typedtree.Tparam_pat p ->
              (match p.pat_desc with
               | Typedtree.Tpat_var (id, _, _) -> Some id
               | Typedtree.Tpat_construct (_, _, [], _) -> None
               | _ -> invalid_arg "unexpected optional probe pattern")
          | Typedtree.Tparam_optional_default _ -> None) source_parameters in
      let actual_outer = List.map fst lambda.Lambda.params in
      let same = List.for_all2 (fun source actual ->
          match source with Some id -> Ident.same id actual | None -> true)
        source_outer actual_outer in
      audit (List.length source_outer = List.length actual_outer && same)
        phase "outer source/fresh parameter map disagree";
      let runtime_outer = List.map (fun parameter -> parameter.Typedtree.fp_param) source_parameters in
      audit (List.length runtime_outer = List.length actual_outer &&
             List.for_all2 Ident.same runtime_outer actual_outer)
        phase "typed runtime parameter identities differ from Lambda";
      let defaults = List.concat_map (fun parameter ->
          match parameter.Typedtree.fp_kind with
          | Typedtree.Tparam_optional_default (pat, default) ->
              (match pat.pat_desc, default.exp_desc with
               | Typedtree.Tpat_var (id, _, _), Typedtree.Texp_constant (Asttypes.Const_int 3) ->
                   Printf.printf "SOURCE_DEFAULT function=%s phase=%s runtime=%s variable=%s literal=3\n"
                     name phase (ident parameter.fp_param) (ident id);
                   [parameter.fp_param, id]
               | _ -> invalid_arg "unexpected default in typed correspondence fixture")
          | Typedtree.Tparam_pat _ -> [])
        source_parameters in
      List.iter (fun (fresh, offset) ->
          let default_found = List.exists (function
              | Lambda.Llet (_, _, id,
                  Lambda.Lifthenelse (Lambda.Lvar optional,
                    Lambda.Lprim (Lambda.Pfield (0, _, _), [Lambda.Lvar same_optional], _),
                    Lambda.Lconst (Lambda.Const_int 3)), _)
                when Ident.same id offset && Ident.same optional fresh
                     && Ident.same same_optional fresh -> true
              | _ -> false) (lambda_nodes lambda.body) in
          audit default_found phase "optional default literal 3 not retained through Lambda";
          audit (List.exists (Ident.same fresh) actual_outer)
            phase "the typed optional runtime parameter must reach Lambda";
          Printf.printf "CHECK phase=%s optional-erasure runtime=%s source=%s literal-default=3\n"
            phase (ident fresh) (ident offset)) defaults;
      audit (defaults <> []) phase "expected default observation"
  | _ -> invalid_arg "source is not an ordinary two-body function"

let audit_exit phase root name width =
  let nodes = lambda_nodes (Lambda.Lfunction (fixture_lambda name root)) in
  let handlers = List.filter_map (function
      | Lambda.Lstaticcatch (_, (label, params), _) when List.length params = width ->
          Some (label, List.map fst params)
      | _ -> None) nodes in
  let raises = List.filter_map (function
      | Lambda.Lstaticraise (label, arguments) when List.length arguments = width ->
          Some (label, List.length arguments)
      | _ -> None) nodes in
  let paired = List.filter (fun (label, _) -> List.exists (fun (other, _) -> label = other) raises)
      handlers in
  audit (paired <> []) phase
    (Printf.sprintf "%s: no paired static catch/raise with %d ordinary values" name width);
  Printf.printf "CHECK phase=%s static-values function=%s handler-count=%d raise-count=%d paired-count=%d width=%d current-backend-guard-16=%b\n"
    phase name (List.length handlers) (List.length raises) (List.length paired) width (width <= 16);
  List.iter (fun (label, ids) ->
      Printf.printf "STATIC_ARGUMENTS phase=%s function=%s label=%d binders=[%s]\n"
        phase name label (String.concat ";" (List.map ident ids))) paired

let audit_staged phase root =
  let first = fixture_lambda "multi_stage" root in
  audit (List.length first.params = 1) phase "multi_stage outer arity";
  match first.body with
  | Lambda.Lfunction second ->
      audit (List.length second.params = 2) phase "multi_stage nested arity";
      Printf.printf "CHECK phase=%s stages function=multi_stage arities=[1;2] raw-nested-Lambda\n" phase
  | _ -> invalid_arg "multi_stage second activation is not nested Lambda"

let focused_correspondence phase structure raw =
  audit_switch phase structure raw "ordinary_dispatch";
  audit_switch phase structure raw "gadt_dispatch";
  audit_aliases phase structure raw "separate_or_aliases";
  optional_default_phase phase structure raw "labelled";
  optional_default_phase phase structure raw "optional_default";
  audit_exit phase raw "or_alias_guard" 0;
  audit_exit phase raw "exit_two_values" 2;
  audit_exit phase raw "exit_sixteen_values" 16;
  audit_exit phase raw "exit_seventeen_values" 17;
  audit_staged phase raw;
  Printf.printf "PASS focused Typedtree-Lambda correspondence: %s; no Wasm emitted\n" phase

let main () =
  let argc = Array.length Sys.argv in
  if argc < 2 || argc > 3 then invalid_arg "compiler_correspondence input.ml [--full]";
  full := argc = 3 && Sys.argv.(2) = "--full";
  if argc = 3 && not !full then invalid_arg "compiler_correspondence input.ml [--full]";
  let filename = Sys.argv.(1) in
  Location.input_name := filename;
  Clflags.nopervasives := false;
  (* Typemod saves an inferred CMI by default even for this in-memory observer.
     Keep the fixture read-only: no artifact of an unexecuted backend is input. *)
  Clflags.dont_write_files := true;
  Load_path.add_dir ~hidden:false Config.standard_library;
  let env = Typemod.initial_env ~loc:(Location.in_file filename)
      ~initially_opened_module:(Some "Stdlib") ~open_implicit_modules:[] in
  let input = open_in_bin filename in
  let lexbuf = Lexing.from_channel input in
  Location.init lexbuf filename;
  let ast = Parse.implementation lexbuf in
  close_in input;
  let unit_info = Unit_info.make ~check_modname:false ~source_file:filename Impl
      (Filename.remove_extension filename) in
  Env.set_current_unit unit_info;
  let implementation = Typemod.type_implementation unit_info env ast in
  let Typedtree.{ structure; coercion; _ } = implementation in
  if !full then Format.printf "TYPEDTREE\n%a@." Printtyped.implementation_with_coercion implementation;
  observer.structure observer structure;
  let program = Translmod.transl_implementation "Correspondence_source" (structure, coercion) in
  Printf.printf "PIPELINE source-Typedtree -> Translmod.transl_implementation -> Lambda_simplif.simplify_lambda (Tmc.rewrite with warnings off)\n";
  Printf.printf "LAMBDA_BEFORE_TMC\n";
  reset_phase ();
  lambda_observer program.code;
  identity_summary "after-Translmod-before-Tmc" !source_bindings !lambda_bindings;
  focused_correspondence "after-Translmod-before-Tmc" structure program.code;
  let raw_bindings = !lambda_bindings in
  let capture_code = Tmc.rewrite program.code in
  Printf.printf "LAMBDA_CURRENT_CAPTURE\n";
  reset_phase ();
  lambda_bindings := Ident.Set.empty;
  lambda_observer capture_code;
  lambda_bindings_after_tmc := !lambda_bindings;
  identity_summary "capture-after-Tmc" !source_bindings !lambda_bindings;
  focused_correspondence "capture-after-Tmc" structure capture_code;
  Printf.printf "IDENTITY raw-to-capture-common=%d raw-only=%d capture-only=%d\n"
    (Ident.Set.cardinal (Ident.Set.inter raw_bindings !lambda_bindings_after_tmc))
    (Ident.Set.cardinal (Ident.Set.diff raw_bindings !lambda_bindings_after_tmc))
    (Ident.Set.cardinal (Ident.Set.diff !lambda_bindings_after_tmc raw_bindings));
  print_ids "IDENTITY source-binders-used-in-raw-or-capture-Lambda"
    (Ident.Set.elements (Ident.Set.inter !source_bindings !lambda_uses));
  if !full then Format.printf "RAWLAMBDA\n%a\nCAPTURE_LAMBDA\n%a@."
      Printlambda.lambda program.code Printlambda.lambda capture_code

let () = try main () with exception_ ->
  Location.report_exception Format.err_formatter exception_; exit 2

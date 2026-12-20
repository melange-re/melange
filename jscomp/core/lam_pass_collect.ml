(* Copyright (C) 2015-2016 Bloomberg Finance L.P.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * In addition to the permissions granted to you by the LGPL, you may combine
 * or link a "work that uses the Library" with a publicly distributed version
 * of this file to produce a combined library or application, then distribute
 * that combined work under the terms of your choosing, with no requirement
 * to comply with the obligations normally placed on you by section 4 of the
 * LGPL version 3 (or the corresponding section of a later version of the LGPL
 * should you choose to use a later version).
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA. *)

open Import

(* Check, it is shared across ident_tbl,
    Only [Lassign] will break such invariant,
    how about guarantee that [Lassign] only check the local ref
    and we track which ids are [Lassign]ed
*)
(*
   might not be the same due to refinement
   assert (old.arity = v)
*)
let annotate (meta : Lam_stats.t) rec_flag (k : Ident.t) (arity : Lam_arity.t)
    lambda call_summary =
  Ident.Hashtbl.replace meta.ident_tbl ~key:k
    ~data:(FunctionId { arity; lambda = Some (lambda, rec_flag); call_summary })

(* see #3609
   we have to update since bounded function lambda
   may contain staled unbounded varaibles
*)
(* match Ident.Hashtbl.find  meta.ident_tbl k  with
   | exception Not_found -> (* FIXME: need do a sanity check of arity is NA or Determin(_,[],_) *)

   | (FunctionId old)  ->
     Ident.Hashtbl.add meta.ident_tbl k
       (FunctionId {arity; lambda = Some (lambda, rec_flag) })
     (* old.arity <- arity   *)
     (* due to we keep refining arity analysis after each round*)
   | _ -> assert false *)
(* TODO -- avoid exception *)

(* it only make senses recording arities for
    function definition,
    alias propgation - and toplevel identifiers, this needs to be exported
*)
let collect_info =
  let find_ident (meta : Lam_stats.t) ident =
    match Ident.Hashtbl.find meta.ident_tbl ident with
    | FunctionId { call_summary; _ } -> call_summary
    | _ | (exception Not_found) -> Lam_call_summary.Unknown
  in
  let summarize meta lam =
    Lam_call_summary.of_lambda lam
      ~arity_of:(Lam_arity_analysis.get_arity meta)
      ~find_ident:(find_ident meta)
      ~find_external:Lam_compile_env.resolve_external_call_summary
  in
  let add_params (meta : Lam_stats.t) params =
    List.iter params ~f:(fun p ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:p
          ~data:(Parameter Lam_arity.na))
  in
  let functor_result (lam : Lam.t) =
    let rec element_of_arity : Js_cmj_format.arity -> Lam_id_kind.Element.t =
      function
      | Single arity | Functor { arity; _ } -> Function arity
      | Submodule arities ->
          ImmutableBlock (Array.map arities ~f:element_of_arity)
    in
    match lam with
    | Lapply { ap_func; ap_args; _ } -> (
        match Lam_arity_analysis.external_field_path ap_func with
        | Some (id, dynamic_import, name, []) -> (
            match
              Lam_compile_env.query_external_id_info ~dynamic_import id name
            with
            | Some
                { arity = Functor { arity = Arity_info ([ n ], _); result }; _ }
              when List.length ap_args = n ->
                Some (Array.map result ~f:element_of_arity)
            | Some { arity = Single _ | Submodule _ | Functor _; _ } | None ->
                None)
        | Some (_, _, _, _ :: _) | None -> None)
    | _ -> None
  in
  let recursive_module_arity = function
    | Lam_arity.Arity_na -> Lam_arity.na
    | Arity_info (arities, tail) ->
        (* This metadata is also used before [Pupdate_mod], when the field
           still contains the unary throwing placeholder from [Pinit_mod].
           Only keep arities shared by both functions, so partial applications
           cannot delay [Undefined_recursive_module]. *)
        Lam_arity.merge_arities [ 1 ] arities true tail
  in
  let rec field_of_shape (meta : Lam_stats.t) (shape : Lam.Constant.t)
      (element : Lam_id_kind.Element.t) : Lam_id_kind.Element.t =
    match (shape, element) with
    | ( Const_int { comment = Pt_recursive_module_shape Function; _ },
        Function arity ) ->
        Function (recursive_module_arity arity)
    | ( Const_int { comment = Pt_recursive_module_shape Function; _ },
        SimpleForm lam ) ->
        Function
          (recursive_module_arity (Lam_arity_analysis.get_arity meta lam))
    | Const_block _, SimpleForm (Lvar id) -> (
        (* Nested modules can be bound separately before [Pupdate_mod]. *)
        match Ident.Hashtbl.find_opt meta.ident_tbl id with
        | Some (ImmutableBlock fields) ->
            field_of_shape meta shape (ImmutableBlock fields)
        | _ -> NA)
    | ( Const_block
          (_, Blk_constructor _, [ Const_block (_, Blk_array, components) ]),
        ImmutableBlock elements )
      when List.length components = Array.length elements ->
        ImmutableBlock
          (Array.map2 (Array.of_list components) elements
             ~f:(fun (component : Lam.Constant.t) element ->
               match component with
               | Const_block (_, Blk_tuple, [ shape; Const_string _ ]) ->
                   field_of_shape meta shape element
               | _ -> NA))
    | _ -> NA
  in
  let rec collect_bind (meta : Lam_stats.t) rec_flag
      (mutability : Asttypes.mutable_flag) (ident : Ident.t) (lam : Lam.t) =
    match lam with
    | Lconst v ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident ~data:(Constant v)
    (* *)
    | Lprim { primitive = Pmakeblock (_, _, Immutable); args = ls; _ } ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident
          ~data:(Lam_id_kind.of_lambda_block ls);
        List.iter ~f:(collect meta) ls
    | Lprim
        { primitive = (Psome | Psome_not_nest) as primitive; args = [ v ]; _ }
      ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident
          ~data:
            (Normal_optional
               { payload = v; not_nested = primitive = Psome_not_nest });
        collect meta v
    | Lprim
        {
          primitive =
            Praw_js_code { code_info = Exp (Js_function { arity; _ }); _ };
          args = _;
          _;
        } ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident
          ~data:
            (FunctionId
               {
                 arity = Lam_arity.info [ arity ] false;
                 lambda = None;
                 call_summary = Lam_call_summary.Unknown;
               })
    | Lprim { primitive = Pnull_to_opt; args = [ (Lvar _ as l) ]; _ } ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident
          ~data:(OptionalBlock (l, Null))
    | Lprim { primitive = Pundefined_to_opt; args = [ (Lvar _ as l) ]; _ } ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident
          ~data:(OptionalBlock (l, Undefined))
    | Lprim { primitive = Pnull_undefined_to_opt; args = [ (Lvar _ as l) ]; _ }
      ->
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident
          ~data:(OptionalBlock (l, Null_undefined))
    | Lglobal_module { id = v; _ } ->
        Lam_util.alias_ident_or_global meta ident v (Module v)
    | Lvar v ->
        (* if Ident.global v then  *)
        let summary = find_ident meta v in
        if Lam_call_summary.is_unknown summary then
          Lam_util.alias_ident_or_global meta ident v NA
        else
          let arity = Lam_arity_analysis.get_arity meta lam in
          Ident.Hashtbl.replace meta.ident_tbl ~key:ident
            ~data:(FunctionId { arity; lambda = None; call_summary = summary })
        (* enven for not subsitution, it still propogate some properties *)
        (* else () *)
    | Lprim
        {
          primitive = Pfield (_, Fld_module { name = field_name });
          args = [ Lglobal_module { id = module_id; dynamic_import } ];
          _;
        } ->
        let arity = Lam_arity_analysis.get_arity meta lam in
        let direct_arity =
          if Lam_arity.first_arity_na arity then None else Some arity
        in
        let call_summary =
          Lam_compile_env.resolve_external_call_summary ~dynamic_import
            module_id field_name ~arity:direct_arity
        in
        if Lam_call_summary.is_unknown call_summary then (
          collect meta lam;
          if Ident.Set.mem ident meta.export_idents then
            annotate meta rec_flag ident arity lam call_summary)
        else
          Ident.Hashtbl.replace meta.ident_tbl ~key:ident
            ~data:(FunctionId { arity; lambda = None; call_summary })
    | Lfunction { params; body; _ }
    (* TODO record parameters ident ?, but it will be broken after inlining *)
      ->
        (* TODO could be optimized in one pass?
            -- since collect meta would iter everywhere,
            so -- it would still iterate internally
        *)
        add_params meta params;
        let arity = Lam_arity_analysis.get_arity meta lam in
        annotate meta rec_flag ident arity lam (summarize meta lam);
        collect meta body
    | x -> (
        collect meta x;
        let is_export_id = Ident.Set.mem ident meta.export_idents in
        match mutability with
        | Mutable ->
            (* a later [Lassign] may change the arity *)
            if is_export_id then
              annotate meta rec_flag ident
                (Lam_arity_analysis.get_arity meta x)
                lam (summarize meta lam)
        | Immutable -> (
            match functor_result x with
            | Some fields ->
                Ident.Hashtbl.replace meta.ident_tbl ~key:ident
                  ~data:(ImmutableBlock fields)
            | None ->
                let arity = Lam_arity_analysis.get_arity meta x in
                if is_export_id || not (Lam_arity.first_arity_na arity) then
                  annotate meta rec_flag ident arity lam (summarize meta lam)))
  and collect meta (lam : Lam.t) =
    match lam with
    | Lconst _ -> ()
    | Lvar _ | Lmutvar _ -> ()
    | Lapply { ap_func = l1; ap_args = ll; _ } ->
        collect meta l1;
        List.iter ~f:(collect meta) ll
    | Lfunction { params; body = l; _ } ->
        (* functor ? *)
        add_params meta params;
        collect meta l
    | Llet (_, ident, arg, body) ->
        collect_bind meta Lam_non_rec Immutable ident arg;
        collect meta body
    | Lmutlet (ident, arg, body) ->
        collect meta arg;
        (* Assignments can change the initializer's arity and call summary.
           Keep the binding unknown across collection passes. *)
        Ident.Hashtbl.replace meta.ident_tbl ~key:ident ~data:NA;
        collect meta body
    | Lletrec (bindings, body) ->
        (match bindings with
        | [ (ident, arg) ] -> collect_bind meta Lam_self_rec Immutable ident arg
        | _ ->
            List.iter
              ~f:(fun (ident, arg) ->
                collect_bind meta Lam_rec Immutable ident arg)
              bindings);
        collect meta body
    | Lglobal_module _ -> ()
    | Lprim
        { primitive = Pupdate_mod; args = [ Lconst shape; Lvar m; value ]; _ }
      -> (
        collect meta value;
        let result = Lam.result_expression value in
        let element =
          match functor_result result with
          | Some fields -> Lam_id_kind.Element.ImmutableBlock fields
          | None -> Lam_id_kind.Element.of_lambda result
        in
        match field_of_shape meta shape element with
        | ImmutableBlock fields ->
            Ident.Hashtbl.replace meta.ident_tbl ~key:m
              ~data:(ImmutableBlock fields)
        | NA | SimpleForm _ | Function _ -> ())
    | Lprim { args; _ } -> List.iter ~f:(collect meta) args
    | Lswitch (l, { sw_failaction; sw_consts; sw_blocks; _ }) ->
        collect meta l;
        List.iter ~f:(fun (_, x) -> collect meta x) sw_consts;
        List.iter ~f:(fun (_, x) -> collect meta x) sw_blocks;
        Option.iter ~f:(collect meta) sw_failaction
    | Lstringswitch (l, sw, d) ->
        collect meta l;
        List.iter ~f:(fun (_, x) -> collect meta x) sw;
        Option.iter ~f:(collect meta) d
    | Lstaticraise (_code, ls) -> List.iter ~f:(collect meta) ls
    | Lstaticcatch (l1, (_, _), l2) ->
        collect meta l1;
        collect meta l2
    | Ltrywith (l1, _, l2) ->
        collect meta l1;
        collect meta l2
    | Lifthenelse (l1, l2, l3) ->
        collect meta l1;
        collect meta l2;
        collect meta l3
    | Lsequence (l1, l2) ->
        collect meta l1;
        collect meta l2
    | Lwhile (l1, l2) ->
        collect meta l1;
        collect meta l2
    | Lfor (_, l1, l2, _dir, l3) ->
        collect meta l1;
        collect meta l2;
        collect meta l3
    | Lassign (_v, l) ->
        (* Lalias-bound variables are never assigned, so don't increase
           v's refcollect meta *)
        collect meta l
    | Lsend (_, m, o, ll, _) ->
        collect meta m;
        collect meta o;
        List.iter ~f:(collect meta) ll
    | Lifused (_v, e) -> collect meta e
  in
  fun (meta : Lam_stats.t) (lam : Lam.t) -> collect meta lam

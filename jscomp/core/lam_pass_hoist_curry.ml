(* Copyright (C) 2026- Authors of Melange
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

type call_position = Outside_loop | Inside_loop | Tail_inside_loop

type usage =
  | Unused
  | Called of { arity : int; position : call_position }
  | Blocked

let hoist_curry ~export_idents lam groups =
  let stable_params =
    (* A Lambda function is not necessarily a fresh JavaScript function:
       [Js_dump.pp_function] may emit [fun x y -> g x y] as [Curry.__2(g)],
       which can return [g] itself. Only accept bodies that keep a function
       wrapper through emission, so a foreign callback with mutable arity
       cannot acquire a cached direct-call path. *)
    let rec fresh_callback (lam : Lam.t) =
      match Lam.result_expression lam with
      | Lfunction { body; params; _ } -> (
          match Lam.result_expression body with
          | Lfunction _ | Lconst _ -> true
          | Lprim
              {
                primitive = Paddint | Psubint | Pmulint;
                args = [ Lvar left; Lvar right ];
                _;
              } ->
              List.exists params ~f:(Ident.same left)
              && List.exists params ~f:(Ident.same right)
          | _ -> false)
      | Lifthenelse (_, first, second) ->
          fresh_callback first && fresh_callback second
      | _ -> false
    in
    List.fold_left
      (Lam_param_arity.local_parameter_arguments ~export_idents lam)
      ~init:Ident.Set.empty
      ~f:(fun stable (param, Nonempty_list.(first :: rest)) ->
        if fresh_callback first && List.for_all rest ~f:fresh_callback then
          Ident.Set.add param stable
        else stable)
  in
  let normalization_plan ~binding_name params body =
    match
      List.filter params ~f:(fun param -> Ident.Set.mem param stable_params)
    with
    | [] -> None
    | _ :: _ as candidates -> (
        let self_name =
          match binding_name with
          | Some name when Lam_hit.hit_variable name body -> Some name
          | None | Some _ -> None
        in
        let exception Unsupported_self_use in
        let usages = Ident.Hashtbl.create 7 in
        List.iter candidates ~f:(fun param ->
            Ident.Hashtbl.replace usages ~key:param ~data:Unused);
        let is_self_name id = Option.exists (Ident.same id) self_name in
        let outermost =
          match self_name with
          | Some _ -> Tail_inside_loop
          | None -> Outside_loop
        in
        let block id =
          match Ident.Hashtbl.find_default usages id ~default:Blocked with
          | Blocked -> ()
          | Unused | Called _ ->
              Ident.Hashtbl.replace usages ~key:id ~data:Blocked
        in
        let record_call id position args =
          match Ident.Hashtbl.find_default usages id ~default:Blocked with
          | Blocked -> ()
          | Unused ->
              let arity = List.length args in
              Ident.Hashtbl.replace usages ~key:id
                ~data:
                  (if arity <= Js_runtime_modules.curry_max_arity then
                     Called { arity; position }
                   else Blocked)
          | Called { arity; position = previous }
            when List.compare_length_with args ~len:arity = 0 -> (
              match (previous, position) with
              | Outside_loop, Outside_loop | Inside_loop, _ -> ()
              | _ ->
                  Ident.Hashtbl.replace usages ~key:id
                    ~data:(Called { arity; position = Inside_loop }))
          | Called _ -> Ident.Hashtbl.replace usages ~key:id ~data:Blocked
        in
        let rec visit position (lam : Lam.t) =
          let visit_operand child =
            match position with
            | Tail_inside_loop -> visit Inside_loop child
            | Outside_loop | Inside_loop -> visit position child
          in
          match lam with
          | Lvar id ->
              if is_self_name id then raise_notrace Unsupported_self_use;
              block id
          | Lapply
              {
                ap_func =
                  Lapply
                    {
                      ap_func = Lvar id;
                      ap_info = { ap_status = App_na; _ };
                      _;
                    };
                ap_info = { ap_status = App_na; _ };
                _;
              } ->
              block id;
              Lam_iter.iter lam ~f:visit_operand
          | Lapply { ap_func = Lvar id; ap_args; _ } when is_self_name id ->
              if not (List.same_length params ap_args) then
                raise_notrace Unsupported_self_use;
              List.iter2 params ap_args ~f:(fun param (arg : Lam.t) ->
                  match arg with
                  | Lvar id when Ident.same id param -> ()
                  | _ ->
                      block param;
                      visit_operand arg)
          | Lapply { ap_func = Lvar id; ap_args; ap_info } ->
              (match (ap_info.ap_status, ap_args) with
              | App_na, _ :: _ :: _ -> record_call id position ap_args
              | App_na, ([] | [ _ ]) | App_uncurry, _ -> block id
              | App_infer_full, _ -> ());
              List.iter ap_args ~f:visit_operand
          | Lwhile _ -> Lam_iter.iter lam ~f:(visit Inside_loop)
          | Lfor (_, start, finish, _, body) ->
              visit_operand start;
              visit_operand finish;
              visit Inside_loop body
          | Lletrec (bindings, body) ->
              let group_ids = Ident.Set.of_list (List.map ~f:fst bindings) in
              if
                List.exists bindings ~f:(fun (_, binding) ->
                    Lam_hit.hit_variables group_ids binding)
              then (
                List.iter bindings ~f:(fun (_, (binding : Lam.t)) ->
                    match binding with
                    | Lfunction { body; _ } -> visit Tail_inside_loop body
                    | binding -> visit position binding);
                visit position body)
              else Lam_iter.iter lam ~f:(visit position)
          | Lfunction { body; _ } -> visit outermost body
          | Llet (_, _, first, second)
          | Lmutlet (_, first, second)
          | Lsequence (first, second) ->
              visit_operand first;
              visit position second
          | Lifthenelse (condition, first, second) ->
              visit_operand condition;
              visit position first;
              visit position second
          | Lswitch (scrutinee, { sw_consts; sw_blocks; sw_failaction; _ }) ->
              visit_operand scrutinee;
              List.iter sw_consts ~f:(fun (_, case) -> visit position case);
              List.iter sw_blocks ~f:(fun (_, case) -> visit position case);
              Option.iter sw_failaction ~f:(visit position)
          | Lstringswitch (scrutinee, cases, default) ->
              visit_operand scrutinee;
              List.iter cases ~f:(fun (_, case) -> visit position case);
              Option.iter default ~f:(visit position)
          | Lstaticcatch _ | Ltrywith _ | Lifused _ ->
              Lam_iter.iter lam ~f:(visit position)
          | Lmutvar _ | Lglobal_module _ | Lconst _ -> ()
          | Lapply _ | Lprim _ | Lstaticraise _ | Lassign _ | Lsend _ ->
              Lam_iter.iter lam ~f:visit_operand
        in
        match visit outermost body with
        | exception Unsupported_self_use -> None
        | () ->
            let adapters =
              List.fold_right candidates ~init:Ident.Map.empty
                ~f:(fun param adapters ->
                  match Ident.Hashtbl.find usages param with
                  | Called { arity; position = Inside_loop } ->
                      Ident.Map.add adapters ~key:param
                        ~data:(arity, Ident.rename param)
                  | Called { position = Outside_loop | Tail_inside_loop; _ }
                  | Unused | Blocked ->
                      adapters)
            in
            if Ident.Map.is_empty adapters then None
            else Some (self_name, adapters))
  in
  let curry_field kind =
    Lam.prim ~primitive:(Pjs_curry kind) ~args:[] ~loc:Location.none
  in
  let rec transform (lam : Lam.t) : Lam.t =
    match lam with
    | Lletrec ([ (name, Lfunction fn) ], rest) ->
        let binding = transform_function ~binding_name:(Some name) fn in
        Lam.letrec [ (name, binding) ] (transform rest)
    | Lfunction fn -> transform_function ~binding_name:None fn
    | _ -> Lam.inner_map lam transform
  and transform_function ~binding_name
      ({ params; body; attr; arity } : Lam.lfunction) =
    let body =
      match normalization_plan ~binding_name params body with
      | None -> transform body
      | Some (self_name, adapters) ->
          let rewrite ~recursive_worker body =
            let rec visit (lam : Lam.t) =
              match lam with
              | Lapply { ap_func = Lvar id; ap_args; ap_info } -> (
                  let apply callee args =
                    Lam.apply (Lam.var callee) args
                      { ap_info with ap_status = App_infer_full }
                  in
                  match (recursive_worker, ap_info.ap_status) with
                  | Some (name, worker), _ when Ident.same id name ->
                      apply worker
                        (List.fold_right2 params ap_args ~init:[]
                           ~f:(fun param arg args ->
                             if Ident.Map.mem param adapters then args
                             else visit arg :: args))
                  | _, App_na -> (
                      match Ident.Map.find_opt id adapters with
                      | Some (_, replacement) ->
                          apply replacement
                            (Lam.var id :: List.map ap_args ~f:visit)
                      | None -> Lam.inner_map lam visit)
                  | _, (App_infer_full | App_uncurry) -> Lam.inner_map lam visit
                  )
              | _ -> Lam.inner_map lam visit
            in
            visit body |> transform
          in
          let body =
            match self_name with
            | None -> rewrite ~recursive_worker:None body
            | Some name ->
                let worker = Ident.rename name in
                let kept =
                  List.filter params ~f:(fun param ->
                      not (Ident.Map.mem param adapters))
                in
                let subst, worker_params =
                  List.fold_left_map kept ~init:Ident.Map.empty
                    ~f:(fun subst param ->
                      let worker_param = Ident.rename param in
                      ( Ident.Map.add subst ~key:param
                          ~data:(Lam.var worker_param),
                        worker_param ))
                in
                let worker_body =
                  Lam_subst.subst subst body
                  |> rewrite ~recursive_worker:(Some (name, worker))
                in
                let worker_fn =
                  Lam.function_ ~attr
                    ~arity:(List.length worker_params)
                    ~params:worker_params ~body:worker_body
                in
                Lam.letrec
                  [ (worker, worker_fn) ]
                  (Lam.apply (Lam.var worker) (List.map kept ~f:Lam.var)
                     {
                       ap_loc = Location.none;
                       ap_inlined = Default_inline;
                       ap_status = App_infer_full;
                     })
          in
          List.fold_right params ~init:body ~f:(fun param body ->
              match Ident.Map.find_opt param adapters with
              | None -> body
              | Some (arity, replacement) ->
                  let actual = Ident.create_local "callback_arity" in
                  let has_arity n =
                    Lam.prim ~primitive:(Pintcomp Ceq)
                      ~args:
                        [
                          Lam.var actual;
                          Lam.const
                            (Const_int { i = Int32.of_int n; comment = None });
                        ]
                      ~loc:Location.none
                  in
                  (* Shared helpers take the callback explicitly. Curried
                     callbacks therefore need no per-invocation adapter, and
                     the first stage can skip its already-known arity check. *)
                  Lam.let_ StrictOpt actual
                    (Lam.prim ~primitive:Pjs_function_length
                       ~args:[ Lam.var param ]
                       ~loc:Location.none)
                    (Lam.let_ StrictOpt replacement
                       (Lam.if_ (has_arity arity)
                          (curry_field (`Direct arity))
                          (Lam.if_ (has_arity 1)
                             (curry_field (`Stage1 arity))
                             (curry_field (`Apply arity))))
                       body))
    in
    Lam.function_ ~attr ~arity ~params ~body
  in
  if Ident.Set.is_empty stable_params then groups
  else
    let simplify lam =
      lam |> Lam_pass_lets_dce.simplify_lets |> Lam_pass_exits.simplify_exits
    in
    List.map groups ~f:(function
      | Lam_group.Single (kind, id, lam) ->
          Lam_group.Single (kind, id, simplify (transform lam))
      | Recursive [ (name, Lfunction fn) ] ->
          Recursive
            [
              (name, simplify (transform_function ~binding_name:(Some name) fn));
            ]
      | Recursive bindings ->
          Recursive
            (List.map bindings ~f:(fun (id, lam) ->
                 (id, simplify (transform lam))))
      | Nop lam -> Nop (simplify (transform lam)))

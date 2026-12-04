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
  | Escapes

let hoist_curry ~export_idents lam =
  let stable_params =
    let rec fresh_callback (lam : Lam.t) =
      match Lam.result_expression lam with
      | Lfunction { body; params; _ } -> (
          match Lam.result_expression body with
          | Lfunction _ | Lconst _ -> true
          | Lprim
              {
                primitive = (Paddint | Psubint | Pmulint);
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
    let candidates =
      List.filter params ~f:(fun param -> Ident.Set.mem param stable_params)
    in
    match candidates with
    | [] -> None
    | _ :: _ ->
        let self_name =
          match binding_name with
          | Some name when Lam_hit.hit_variable name body -> Some name
          | None | Some _ -> None
        in
        let exception Self_escaped in
        let usages = Ident.Hashtbl.create 7 in
        List.iter candidates ~f:(fun param ->
            Ident.Hashtbl.replace usages ~key:param ~data:Unused);
        let is_self_name id =
          match self_name with Some name -> Ident.same id name | None -> false
        in
        let outermost =
          match self_name with Some _ -> Tail_inside_loop | None -> Outside_loop
        in
        let escape id =
          if Ident.Hashtbl.mem usages id then
            Ident.Hashtbl.replace usages ~key:id ~data:Escapes
        in
        let record_call id position args =
          match Ident.Hashtbl.find_opt usages id with
          | None | Some Escapes -> ()
          | Some previous ->
              let arity = List.length args in
              match previous with
              | Called call when call.arity = arity -> (
                  match (call.position, position) with
                  | Outside_loop, Outside_loop -> ()
                  | _ ->
                      Ident.Hashtbl.replace usages ~key:id
                        ~data:(Called { arity; position = Inside_loop }))
              | Unused when arity <= Js_runtime_modules.curry_max_arity ->
                  Ident.Hashtbl.replace usages ~key:id
                    ~data:(Called { arity; position })
              | Unused | Called _ | Escapes -> escape id
        in
        let rec visit position (lam : Lam.t) =
          let visit_operand child =
            match position with
            | Tail_inside_loop -> visit Inside_loop child
            | Outside_loop | Inside_loop -> visit position child
          in
          match lam with
          | Lvar id ->
              if is_self_name id then raise_notrace Self_escaped;
              escape id
          | Lapply
              {
                ap_func =
                  Lapply
                    { ap_func = Lvar id; ap_info = { ap_status = App_na; _ }; _ };
                ap_info = { ap_status = App_na; _ };
                _;
              }
            when Ident.Hashtbl.mem usages id ->
              escape id;
              Lam_iter.iter lam ~f:visit_operand
          | Lapply { ap_func = Lvar id; ap_args; ap_info } ->
              if is_self_name id then (
                if not (List.same_length ap_args params) then
                  raise_notrace Self_escaped;
                List.iter2 ap_args params ~f:(fun (arg : Lam.t) param ->
                    match arg with
                    | Lvar arg when Ident.same arg param -> ()
                    | arg ->
                        escape param;
                        visit_operand arg))
              else (
                (match (ap_info.ap_status, ap_args) with
                | App_na, _ :: _ :: _ -> record_call id position ap_args
                | App_na, ([] | [ _ ]) | App_uncurry, _ -> escape id
                | App_infer_full, _ -> ());
                List.iter ap_args ~f:visit_operand)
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
        | exception Self_escaped -> None
        | () ->
            List.filter_map candidates ~f:(fun param ->
                match Ident.Hashtbl.find usages param with
                | Called { arity; position = Inside_loop } -> Some (param, arity)
                | Called { position = Outside_loop | Tail_inside_loop; _ }
                | Unused | Escapes -> None)
            |> Nonempty_list.of_list
            |> Option.map ~f:(fun callbacks -> (self_name, callbacks))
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
      | Some (self_name, callbacks) ->
          let replacements, adapters =
            List.fold_right (Nonempty_list.to_list callbacks)
              ~init:(Ident.Map.empty, [])
              ~f:(fun (param, arity) (replacements, adapters) ->
                let replacement = Ident.rename param in
                ( Ident.Map.add replacements ~key:param ~data:replacement,
                  (param, arity, replacement) :: adapters ))
          in
          let rec rewrite ~recursive_worker (lam : Lam.t) =
            match lam with
            | Lapply { ap_func = Lvar id; ap_args; ap_info } -> (
                let apply callee args =
                  Lam.apply (Lam.var callee) args
                    { ap_info with ap_status = App_infer_full }
                in
                match (ap_info.ap_status, recursive_worker) with
                | _, Some (name, worker) when Ident.same id name ->
                    apply worker
                      (List.fold_right2 params ap_args ~init:[]
                         ~f:(fun param arg args ->
                           if Ident.Map.mem param replacements then args
                           else rewrite ~recursive_worker arg :: args))
                | App_na, _ -> (
                    match Ident.Map.find_opt id replacements with
                    | Some replacement ->
                        apply replacement
                          (List.map ap_args ~f:(rewrite ~recursive_worker))
                    | None -> Lam.inner_map lam (rewrite ~recursive_worker))
                | (App_infer_full | App_uncurry), _ ->
                    Lam.inner_map lam (rewrite ~recursive_worker))
            | _ -> Lam.inner_map lam (rewrite ~recursive_worker)
          in
          let body =
            match self_name with
            | None -> transform (rewrite ~recursive_worker:None body)
            | Some name ->
                let worker = Ident.rename name in
                let kept =
                  List.filter params ~f:(fun param ->
                      not (Ident.Map.mem param replacements))
                in
                let subst, worker_params =
                  List.fold_left_map kept ~init:Ident.Map.empty
                    ~f:(fun subst param ->
                      let worker_param = Ident.rename param in
                      ( Ident.Map.add subst ~key:param ~data:(Lam.var worker_param),
                        worker_param ))
                in
                let worker_body =
                  Lam_subst.subst subst body
                  |> rewrite ~recursive_worker:(Some (name, worker))
                  |> transform
                in
                let worker_fn =
                  Lam.function_ ~attr ~arity:(List.length worker_params)
                    ~params:worker_params ~body:worker_body
                in
                Lam.letrec [ (worker, worker_fn) ]
                  (Lam.apply (Lam.var worker) (List.map kept ~f:Lam.var)
                     {
                       ap_loc = Location.none;
                       ap_inlined = Default_inline;
                       ap_status = App_infer_full;
                     })
          in
          List.fold_right adapters ~init:body
            ~f:(fun (param, arity, replacement) body ->
              Lam.let_ StrictOpt replacement
                (Lam_eta_conversion.unsafe_adjust_to_arity ~loc:Location.none
                   ~to_:arity (Lam.var param))
                body)
    in
    Lam.function_ ~attr ~arity ~params ~body
  in
  if Ident.Set.is_empty stable_params then lam else transform lam

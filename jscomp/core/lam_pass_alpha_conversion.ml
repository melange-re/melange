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

let alpha_conversion (meta : Lam_stats.t) (lam : Lam.t) : Lam.t =
  let rec populateApplyInfo (args_arity : int list) (len : int) (fn : Lam.t)
      (args : Lam.t list) ap_info : Lam.t =
    match args_arity with
    | [] -> Lam.apply fn args ap_info
    | 0 :: _ when len <= 1 -> Lam.apply fn args ap_info
    | x :: rest_arities ->
        let x, stage_info =
          if x = 0 then
            (* Curry consumes one OCaml argument at a zero-arity stage. Keep
               that adapter, then normalize applications of its result. *)
            (1, { ap_info with ap_status = App_na })
          else (x, { ap_info with ap_status = App_infer_full })
        in
        if x = len then Lam.apply fn args stage_info
        else if x > len then
          Lam_eta_conversion.transform_under_supply (x - len) stage_info fn args
        else
          let first, rest = List.split_at args x in
          (* The callee and arguments are already simplified. Revisit neither
             them nor the normalized prefix while advancing through stages. *)
          populateApplyInfo rest_arities (len - x)
            (Lam.apply fn first stage_info)
            rest ap_info
  in
  (* TODO refien *)
  let rec simpl (lam : Lam.t) =
    match lam with
    | Lconst _ -> lam
    | Lvar _ | Lmutvar _ -> lam
    | Lapply { ap_func; ap_args; ap_info } ->
        (* detect functor application *)
        let args_arity =
          Lam_arity.extract_arity (Lam_arity_analysis.get_arity meta ap_func)
        in
        let len = List.length ap_args in
        let fn = simpl ap_func in
        let args = List.map ~f:simpl ap_args in
        let stable (arg : Lam.t) =
          match arg with Lvar _ | Lconst _ -> true | _ -> false
        in
        let capture_args =
          match args_arity with
          | first :: _ ->
              let first = if first = 0 then 1 else first in
              len > first
              &&
              let _, rest = List.split_at args first in
              not (List.for_all rest ~f:stable)
          | [] -> false
        in
        if not capture_args then
          populateApplyInfo args_arity len fn args ap_info
        else
          (* All supplied arguments must be evaluated before the first call.
             Capture them once before normalizing the individual stages. *)
          let args, bindings =
            List.fold_right (fn :: args) ~init:([], [])
              ~f:(fun arg (args, bindings) ->
                if stable arg then (arg :: args, bindings)
                else
                  let id = Ident.create_local "apply_arg" in
                  (Lam.var id :: args, (id, arg) :: bindings))
          in
          let (fn :: args) = Nonempty_list.of_list_exn args in
          List.fold_right bindings
            ~init:(populateApplyInfo args_arity len fn args ap_info)
            ~f:(fun (id, arg) body -> Lam.let_ Strict id arg body)
    | Llet (str, v, l1, l2) -> Lam.let_ str v (simpl l1) (simpl l2)
    | Lmutlet (v, l1, l2) -> Lam.mutlet v (simpl l1) (simpl l2)
    | Lletrec (bindings, body) ->
        let bindings = List.map_snd bindings ~f:simpl in
        Lam.letrec bindings (simpl body)
    | Lglobal_module _ -> lam
    | Lprim { primitive = Pjs_fn_make len as primitive; args = [ arg ]; loc }
      -> (
        match
          Lam_arity.get_first_arity (Lam_arity_analysis.get_arity meta arg)
        with
        | Some x ->
            let arg = simpl arg in
            Lam_eta_conversion.unsafe_adjust_to_arity ~loc ~to_:len ~from:x arg
        | None -> Lam.prim ~primitive ~args:[ simpl arg ] ~loc)
    | Lprim { primitive; args; loc } ->
        Lam.prim ~primitive ~args:(List.map ~f:simpl args) ~loc
    | Lfunction { arity; params; body; attr } ->
        (* Lam_mk.lfunction kind params (simpl l) *)
        Lam.function_ ~arity ~params ~body:(simpl body) ~attr
    | Lswitch
        ( l,
          {
            sw_failaction;
            sw_consts;
            sw_blocks;
            sw_blocks_full;
            sw_consts_full;
            sw_names;
          } ) ->
        Lam.switch (simpl l)
          {
            sw_consts = List.map_snd sw_consts ~f:simpl;
            sw_blocks = List.map_snd sw_blocks ~f:simpl;
            sw_consts_full;
            sw_blocks_full;
            sw_failaction = Option.map ~f:simpl sw_failaction;
            sw_names;
          }
    | Lstringswitch (l, sw, d) ->
        Lam.stringswitch (simpl l) (List.map_snd sw ~f:simpl)
          (Option.map ~f:simpl d)
    | Lstaticraise (i, ls) -> Lam.staticraise i (List.map ~f:simpl ls)
    | Lstaticcatch (l1, ids, l2) -> Lam.staticcatch (simpl l1) ids (simpl l2)
    | Ltrywith (l1, v, l2) -> Lam.try_ (simpl l1) v (simpl l2)
    | Lifthenelse (l1, l2, l3) -> Lam.if_ (simpl l1) (simpl l2) (simpl l3)
    | Lsequence (l1, l2) -> Lam.seq (simpl l1) (simpl l2)
    | Lwhile (l1, l2) -> Lam.while_ (simpl l1) (simpl l2)
    | Lfor (flag, l1, l2, dir, l3) ->
        Lam.for_ flag (simpl l1) (simpl l2) dir (simpl l3)
    | Lassign (v, l) ->
        (* Lalias-bound variables are never assigned, so don't increase
           v's refsimpl *)
        Lam.assign v (simpl l)
    | Lsend (u, m, o, ll, loc) ->
        Lam.send u (simpl m) (simpl o) (List.map ~f:simpl ll) ~loc
    | Lifused (v, e) -> Lam.ifused v (simpl e)
  in

  simpl lam

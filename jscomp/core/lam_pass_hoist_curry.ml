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

type function_info = {
  key : Ident.t;
  params : Ident.t list;
  self_name : Ident.t option;
  mutable unsupported_self_use : bool;
}

type parameter_usage = { owner : function_info; mutable usage : usage }

type positions = {
  current : function_info option;
  local : call_position;
  captured_nonrecursive : call_position;
  captured_recursive : call_position;
}

type worker = { name : Ident.t; keep : bool list }
type plan = Ident.t option * (int * Ident.t) Ident.Map.t

type rewrites = {
  plans : plan Ident.Map.t;
  callbacks : Ident.t Ident.Map.t;
  workers : worker Ident.Map.t;
  renames : Ident.t Ident.Map.t;
}

let visit_group ~visit ~bindings = function
  | Lam_group.Single (_, _, lam) | Nop lam -> visit lam
  | Recursive defs -> bindings defs

(* Determine recursive groups in one walk. A group's names are active only
   while visiting its definitions, including nested closures, not its body. *)
let recursive_groups groups =
  let active = Ident.Hashtbl.create 17 in
  let groups_by_name = Ident.Hashtbl.create 17 in
  let use id =
    Option.iter (Ident.Hashtbl.find_opt active id) ~f:(fun recursive ->
        recursive := true)
  in
  let rec visit (lam : Lam.t) =
    match lam with
    | Lvar id | Lmutvar id -> use id
    | Lassign (id, value) ->
        use id;
        visit value
    | Lletrec (defs, body) ->
        bindings defs;
        visit body
    | _ -> Lam_iter.iter lam ~f:visit
  and bindings defs =
    let recursive = ref false in
    List.iter defs ~f:(fun (id, _) ->
        Ident.Hashtbl.add active ~key:id ~data:recursive;
        Ident.Hashtbl.add groups_by_name ~key:id ~data:recursive);
    List.iter defs ~f:(fun (_, lam) -> visit lam);
    List.iter defs ~f:(fun (id, _) -> Ident.Hashtbl.remove active id)
  in
  List.iter groups ~f:(visit_group ~visit ~bindings);
  fun defs ->
    match defs with
    | [] -> false
    | (id, _) :: _ -> !(Ident.Hashtbl.find groups_by_name id)

let outermost info =
  match info.self_name with Some _ -> Tail_inside_loop | None -> Outside_loop

let operand_position = function
  | Tail_inside_loop -> Inside_loop
  | (Outside_loop | Inside_loop) as position -> position

let operand positions =
  {
    positions with
    local = operand_position positions.local;
    captured_nonrecursive = operand_position positions.captured_nonrecursive;
    captured_recursive = operand_position positions.captured_recursive;
  }

let inside_loop positions =
  {
    positions with
    local = Inside_loop;
    captured_nonrecursive = Inside_loop;
    captured_recursive = Inside_loop;
  }

(* Keep in sync with [max_first_arity] in runtime/gen/gen_curry.ml. *)
let max_first_arity = 3

let analyze_groups ~stable_params groups =
  let is_recursive = recursive_groups groups in
  let plans = ref Ident.Map.empty in
  let parameters = Ident.Hashtbl.create 17 in
  let active_self = Ident.Hashtbl.create 17 in
  let block id =
    Option.iter (Ident.Hashtbl.find_opt parameters id) ~f:(fun use ->
        use.usage <- Blocked)
  in
  let record_call id positions args =
    Option.iter (Ident.Hashtbl.find_opt parameters id) ~f:(fun use ->
        let position =
          match positions.current with
          | Some current when Ident.same current.key use.owner.key ->
              positions.local
          | _ -> (
              match use.owner.self_name with
              | None -> positions.captured_nonrecursive
              | Some _ -> positions.captured_recursive)
        in
        match use.usage with
        | Blocked -> ()
        | Unused ->
            let arity = List.length args in
            let first_stages = Ident.Map.find id stable_params in
            (* Every known first stage must have a fast path. Otherwise an
               indirect call to Curry._N can make the common case slower. *)
            use.usage <-
              (if
                 arity <= Js_runtime_modules.curry_max_arity
                 && Int.Set.for_all first_stages ~f:(fun first ->
                     first = arity || (first > 0 && first <= max_first_arity))
               then Called { arity; position }
               else Blocked)
        | Called { arity; position = previous }
          when List.compare_length_with args ~len:arity = 0 -> (
            match (previous, position) with
            | Outside_loop, Outside_loop | Inside_loop, _ -> ()
            | _ -> use.usage <- Called { arity; position = Inside_loop })
        | Called _ -> use.usage <- Blocked)
  in
  let rec visit positions (lam : Lam.t) =
    let visit_operand child = visit (operand positions) child in
    match lam with
    | Lvar id ->
        Option.iter (Ident.Hashtbl.find_opt active_self id) ~f:(fun info ->
            info.unsupported_self_use <- true);
        block id
    | Lapply
        {
          ap_func =
            Lapply { ap_func = Lvar id; ap_info = { ap_status = App_na; _ }; _ };
          ap_info = { ap_status = App_na; _ };
          _;
        } ->
        block id;
        Lam_iter.iter lam ~f:visit_operand
    | Lapply { ap_func = Lvar id; ap_args; ap_info } -> (
        match Ident.Hashtbl.find_opt active_self id with
        | Some info ->
            if List.same_length info.params ap_args then
              List.iter2 info.params ap_args ~f:(fun param (arg : Lam.t) ->
                  match arg with
                  | Lvar id when Ident.same id param -> ()
                  | _ ->
                      block param;
                      visit_operand arg)
            else (
              info.unsupported_self_use <- true;
              List.iter ap_args ~f:visit_operand)
        | None ->
            (match (ap_info.ap_status, ap_args) with
            | App_na, _ :: _ :: _ -> record_call id positions ap_args
            | App_na, ([] | [ _ ]) | (App_uncurry | App_type_full), _ ->
                block id
            | App_infer_full, _ -> ());
            List.iter ap_args ~f:visit_operand)
    | Lwhile _ -> Lam_iter.iter lam ~f:(visit (inside_loop positions))
    | Lfor (_, start, finish, _, body) ->
        visit_operand start;
        visit_operand finish;
        visit (inside_loop positions) body
    | Lletrec (defs, body) ->
        bindings positions defs;
        visit positions body
    | Lfunction fn -> visit_function ~self_name:None ~recursive:false fn
    | Llet (_, _, first, second)
    | Lmutlet (_, first, second)
    | Lsequence (first, second) ->
        visit_operand first;
        visit positions second
    | Lifthenelse (condition, first, second) ->
        visit_operand condition;
        visit positions first;
        visit positions second
    | Lswitch (scrutinee, { sw_consts; sw_blocks; sw_failaction; _ }) ->
        visit_operand scrutinee;
        List.iter sw_consts ~f:(fun (_, case) -> visit positions case);
        List.iter sw_blocks ~f:(fun (_, case) -> visit positions case);
        Option.iter sw_failaction ~f:(visit positions)
    | Lstringswitch (scrutinee, cases, default) ->
        visit_operand scrutinee;
        List.iter cases ~f:(fun (_, case) -> visit positions case);
        Option.iter default ~f:(visit positions)
    | Lstaticcatch _ | Ltrywith _ | Lifused _ ->
        Lam_iter.iter lam ~f:(visit positions)
    | Lmutvar _ | Lglobal_module _ | Lconst _ -> ()
    | Lapply _ | Lprim _ | Lstaticraise _ | Lassign _ | Lsend _ ->
        Lam_iter.iter lam ~f:visit_operand
  and bindings positions defs =
    let recursive = is_recursive defs in
    List.iter defs ~f:(fun (name, (lam : Lam.t)) ->
        match lam with
        | Lfunction fn ->
            let self_name =
              match defs with [ _ ] when recursive -> Some name | _ -> None
            in
            visit_function ~self_name ~recursive fn
        | lam -> visit positions lam)
  and visit_function ~self_name ~recursive ({ params; body; _ } : Lam.lfunction)
      =
    let candidates =
      List.filter params ~f:(fun param -> Ident.Map.mem param stable_params)
    in
    let current =
      match (params, candidates) with
      | key :: _, _ :: _ ->
          let info = { key; params; self_name; unsupported_self_use = false } in
          List.iter candidates ~f:(fun param ->
              Ident.Hashtbl.add parameters ~key:param
                ~data:{ owner = info; usage = Unused });
          Option.iter self_name ~f:(fun id ->
              Ident.Hashtbl.add active_self ~key:id ~data:info);
          Some info
      | _ -> None
    in
    (* Entering a closure resets the position of captured callbacks to their
       owner's entry position. Recursive bindings instead make their captured
       callbacks repeated uses. The new function's own parameters retain its
       own entry position, even in a mutually recursive group. *)
    visit
      {
        current;
        local = Option.fold current ~none:Outside_loop ~some:outermost;
        captured_nonrecursive =
          (if recursive then Tail_inside_loop else Outside_loop);
        captured_recursive = Tail_inside_loop;
      }
      body;
    Option.iter self_name ~f:(Ident.Hashtbl.remove active_self);
    (* All uses of a parameter, including captures, are inside its body. *)
    match current with
    | None | Some { unsupported_self_use = true; _ } -> ()
    | Some info ->
        let adapters =
          List.fold_right candidates ~init:Ident.Map.empty ~f:(fun param acc ->
              match (Ident.Hashtbl.find parameters param).usage with
              | Called { arity; position = Inside_loop } ->
                  Ident.Map.add acc ~key:param ~data:(arity, Ident.rename param)
              | Unused | Blocked | Called _ -> acc)
        in
        if not (Ident.Map.is_empty adapters) then
          plans := Ident.Map.add !plans ~key:info.key ~data:(self_name, adapters)
  in
  let initial =
    {
      current = None;
      local = Outside_loop;
      captured_nonrecursive = Outside_loop;
      captured_recursive = Tail_inside_loop;
    }
  in
  fun group ->
    plans := Ident.Map.empty;
    visit_group group ~visit:(visit initial) ~bindings:(bindings initial);
    !plans

let guard_entry ~rewrite ~params adapters (lam : Lam.t) =
  (* Return from a cheap empty case before selecting any dispatchers.
     Duplicate only immutable values and comparisons without coercions.
     Never repeat a call, mutable read, or property access. A trivial return
     also bounds the extra code independently of the size of the function. *)
  let value (lam : Lam.t) =
    match lam with
    | Lvar id -> not (Ident.Map.mem id adapters)
    | Lconst
        (Const_int _ | Const_js_true | Const_js_false | Const_js_undefined _) ->
        true
    | _ -> false
  in
  let condition (lam : Lam.t) =
    match lam with
    | Lvar _ -> value lam
    | Lprim { primitive = Pintcomp (Ceq | Cne); args = [ left; right ]; _ } ->
        value left && value right
    | _ -> false
  in
  let guard_for (first : Lam.t) (last : Lam.t) direction result =
    match (first, last) with
    | (Lvar id, Lconst (Const_int _) | Lconst (Const_int _), Lvar id)
      when List.exists params ~f:(Ident.same id)
           && not (Ident.Map.mem id adapters) ->
        (* A relational comparison on a foreign object can call valueOf.
           Only repeat it for numeric bounds. *)
        let prim primitive args =
          Lam.prim ~primitive ~args ~loc:Location.none
        in
        let cmp =
          match direction with Asttypes.Upto -> Lambda.Cgt | Downto -> Clt
        in
        let empty = prim (Pintcomp cmp) [ first; last ] in
        let test = prim Psequand [ prim Pisint [ Lam.var id ]; empty ] in
        let result = rewrite result in
        fun body -> Lam.if_ test result body
    | _ -> Fun.id
  in
  match lam with
  | Lfor (_, first, last, direction, _) ->
      guard_for first last direction Lam.unit
  | Lmutlet
      ( acc,
        init,
        Lsequence (Lfor (_, first, last, direction, _), (Lvar id | Lmutvar id))
      )
    when Ident.same acc id && value init ->
      guard_for first last direction init
  | Lifthenelse (test, first, _) when condition test && value first ->
      let test = rewrite test in
      let first = rewrite first in
      fun body -> Lam.if_ test first body
  | Lifthenelse (test, _, second) when condition test && value second ->
      let test = rewrite test in
      let second = rewrite second in
      fun body -> Lam.if_ test body second
  | _ -> Fun.id

let hoist_curry ~export_idents lam groups =
  let stable_params =
    (* A Lambda function is not necessarily a fresh JavaScript function:
       [Js_dump.pp_function] may emit [fun x y -> g x y] as [Curry.__2(g)],
       which can return [g] itself. Only accept bodies that keep a function
       wrapper through emission, so a foreign callback with mutable arity
       cannot acquire a cached direct-call path. *)
    let fresh_wrapper params body =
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
      | _ -> false
    in
    let rec collect arities = function
      | [] -> Some arities
      | arg :: rest -> (
          match Lam.result_expression arg with
          | Lfunction { body; params; arity; _ } when fresh_wrapper params body
            ->
              collect (Int.Set.add arity arities) rest
          | Lifthenelse (_, first, second) ->
              collect arities (first :: second :: rest)
          | _ -> None)
    in
    List.fold_left
      (Lam_param_arity.local_parameter_arguments ~export_idents lam)
      ~init:Ident.Map.empty ~f:(fun stable (param, args) ->
        match collect Int.Set.empty (Nonempty_list.to_list args) with
        | Some data -> Ident.Map.add stable ~key:param ~data
        | None -> stable)
  in
  if Ident.Map.is_empty stable_params then groups
  else
    let analyze = analyze_groups ~stable_params groups in
    let curry_field kind =
      Lam.prim ~primitive:(Pjs_curry kind) ~args:[] ~loc:Location.none
    in
    (* Carry all enclosing rewrites into a single traversal. In particular,
       renaming worker parameters must not copy their entire nested bodies
       before those bodies are transformed again. *)
    let rec transform rewrites (lam : Lam.t) : Lam.t =
      match lam with
      | Lvar id | Lmutvar id -> (
          match Ident.Map.find_opt id rewrites.renames with
          | None -> lam
          | Some replacement -> Lam.var replacement)
      | Lletrec ([ (name, Lfunction fn) ], rest) ->
          let binding = transform_function rewrites fn in
          Lam.letrec [ (name, binding) ] (transform rewrites rest)
      | Lfunction fn -> transform_function rewrites fn
      | Lapply { ap_func = Lvar id; ap_args; ap_info } -> (
          let apply callee args =
            Lam.apply (Lam.var callee) args
              { ap_info with ap_status = App_infer_full }
          in
          match Ident.Map.find_opt id rewrites.workers with
          | Some worker ->
              apply worker.name
                (List.fold_right2 worker.keep ap_args ~init:[]
                   ~f:(fun keep arg args ->
                     if keep then transform rewrites arg :: args else args))
          | None -> (
              match
                (ap_info.ap_status, Ident.Map.find_opt id rewrites.callbacks)
              with
              | App_na, Some replacement ->
                  apply replacement
                    (Lam.var id :: List.map ap_args ~f:(transform rewrites))
              | _ -> Lam.inner_map lam (transform rewrites)))
      | _ -> Lam.inner_map lam (transform rewrites)
    and transform_function rewrites
        ({ params; body; attr; arity } : Lam.lfunction) =
      let plan =
        match params with
        | [] -> None
        | key :: _ -> Ident.Map.find_opt key rewrites.plans
      in
      let body =
        match plan with
        | None -> transform rewrites body
        | Some (self_name, adapters) ->
            let callbacks =
              Ident.Map.fold adapters ~init:rewrites.callbacks
                ~f:(fun ~key ~data:(_, replacement) acc ->
                  Ident.Map.add acc ~key ~data:replacement)
            in
            let rewrites = { rewrites with callbacks } in
            let guard =
              guard_entry ~rewrite:(transform rewrites) ~params adapters body
            in
            let body =
              match self_name with
              | None -> transform rewrites body
              | Some name ->
                  let worker = Ident.rename name in
                  let keep =
                    List.map params ~f:(fun param ->
                        not (Ident.Map.mem param adapters))
                  in
                  let kept =
                    List.filter params ~f:(fun param ->
                        not (Ident.Map.mem param adapters))
                  in
                  let renames, worker_params =
                    List.fold_left_map kept ~init:rewrites.renames
                      ~f:(fun renames param ->
                        let worker_param = Ident.rename param in
                        ( Ident.Map.add renames ~key:param ~data:worker_param,
                          worker_param ))
                  in
                  let worker_body =
                    transform
                      {
                        rewrites with
                        renames;
                        workers =
                          Ident.Map.add rewrites.workers ~key:name
                            ~data:{ name = worker; keep };
                      }
                      body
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
                    (* Test only the observed first stages. Fall back to
                       Curry._N if the emitted JS length differs. *)
                    let dispatch =
                      Int.Set.fold
                        (Ident.Map.find param stable_params)
                        ~init:(curry_field (`Apply arity))
                        ~f:(fun first fallback ->
                          let helper =
                            if first = arity then `Direct arity
                            else `Stage (first, arity)
                          in
                          Lam.if_ (has_arity first) (curry_field helper)
                            fallback)
                    in
                    Lam.let_ StrictOpt actual
                      (Lam.prim ~primitive:Pjs_function_length
                         ~args:[ Lam.var param ]
                         ~loc:Location.none)
                      (Lam.let_ StrictOpt replacement dispatch body))
            |> guard
      in
      Lam.function_ ~attr ~arity ~params ~body
    in
    List.map groups ~f:(fun group ->
        let plans = analyze group in
        if Ident.Map.is_empty plans then group
        else
          let transform =
            transform
              {
                plans;
                callbacks = Ident.Map.empty;
                workers = Ident.Map.empty;
                renames = Ident.Map.empty;
              }
          in
          match group with
          | Lam_group.Single (kind, id, lam) ->
              Lam_group.Single (kind, id, transform lam)
          | Recursive bindings ->
              Recursive
                (List.map bindings ~f:(fun (id, lam) -> (id, transform lam)))
          | Nop lam -> Nop (transform lam))

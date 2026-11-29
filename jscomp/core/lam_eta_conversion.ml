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

module L = struct
  let param = "param"
  let partial_arg = "partial_arg"
end

let append_var_args args params =
  let var_params =
    List.fold_right params ~init:[] ~f:(fun param acc -> Lam.var param :: acc)
  in
  List.fold_right args ~init:var_params ~f:(fun arg acc -> arg :: acc)

let var_args params =
  match params with
  | [] -> []
  | [ p0 ] -> [ Lam.var p0 ]
  | [ p0; p1 ] -> [ Lam.var p0; Lam.var p1 ]
  | [ p0; p1; p2 ] -> [ Lam.var p0; Lam.var p1; Lam.var p2 ]
  | [ p0; p1; p2; p3 ] -> [ Lam.var p0; Lam.var p1; Lam.var p2; Lam.var p3 ]
  | [ p0; p1; p2; p3; p4 ] ->
      [ Lam.var p0; Lam.var p1; Lam.var p2; Lam.var p3; Lam.var p4 ]
  | _ ->
      List.fold_right params ~init:[] ~f:(fun param acc -> Lam.var param :: acc)

let append_var_params params extra_params =
  List.fold_right params ~init:(var_args extra_params) ~f:(fun param acc ->
      Lam.var param :: acc)

let split_at_arity xs n =
  match (n, xs) with
  | 1, x0 :: rest -> ([ x0 ], rest)
  | 2, x0 :: x1 :: rest -> ([ x0; x1 ], rest)
  | 3, x0 :: x1 :: x2 :: rest -> ([ x0; x1; x2 ], rest)
  | 4, x0 :: x1 :: x2 :: x3 :: rest -> ([ x0; x1; x2; x3 ], rest)
  | 5, x0 :: x1 :: x2 :: x3 :: x4 :: rest -> ([ x0; x1; x2; x3; x4 ], rest)
  | _ -> List.split_at xs n

(*
  let f x y =  x + y
  Invariant: there is no currying
  here since f's arity is 2, no side effect
  f 3 --> function(y) -> f 3 y
*)

(*
   [transform n loc status fn args]
   n is the number of missing arguments required for [fn].
   Return a function of airty [n]
*)
let transform_under_supply n ap_info fn args =
  let args, bindings =
    List.fold_right (fn :: args) ~init:([], [])
      ~f:(fun (lam : Lam.t) (acc, bind) ->
        match lam with
        | Lvar _
        | Lconst
            ( Const_int _ | Const_char _ | Const_string _ | Const_float _
            | Const_pointer _ | Const_js_true | Const_js_false
            | Const_js_undefined _ )
        | Lprim
            {
              primitive = Pfield (_, Fld_module _);
              args = [ (Lglobal_module _ | Lvar _) ];
              _;
            } ->
            (lam :: acc, bind)
        | _ ->
            (* Even a pure allocation must happen once to preserve identity. *)
            let v = Ident.create_local L.partial_arg in
            (Lam.var v :: acc, (v, lam) :: bind))
  in
  let (fn :: args) = Nonempty_list.of_list_exn args in
  let rest =
    let extra_args =
      List.init ~len:n ~f:(fun _ -> Ident.create_local L.param)
    in
    Lam.function_ ~arity:n ~params:extra_args
      ~attr:Lambda.default_function_attribute
      ~body:(Lam.apply fn (append_var_args args extra_args) ap_info)
  in
  match bindings with
  | [] ->
      (* More than no side effect in the [args],
         we try to avoid computation, so even if
         [x + y] is side effect free, we need eval it only once
      *)
      (* TODO: Note we could adjust [fn] if [fn] is already a function
         But it is dangerous to change the arity
         of an existing function which may cause inconsistency
      *)
      rest
  | bindings ->
      List.fold_left bindings ~init:rest ~f:(fun lam (id, x) ->
          Lam.let_ Strict id x lam)

(* Invariant: mk0 : (unit -> 'a0) -> 'a0 t
                TODO: this case should be optimized,
                we need check where we handle [arity=0]
                as a special case --
                if we do an optimization before compiling
                into lambda

   {[Fn.mk0]} is not intended for use by normal users

   so we assume [Fn.mk0] is only used in such cases
   {[
     Fn.mk0 (fun _ -> .. )
   ]}
   when it is passed as a function directly
*)
(*TODO: can be optimized ?
  {[\ x y -> (\u -> body x) x y]}
  {[\u x -> body x]}
    rewrite rules
  {[
    \x -> body
          --
          \y (\x -> body ) y
  ]}
  {[\ x y -> (\a b c -> g a b c) x y]}
  {[ \a b -> \c -> g a b c ]}
*)

(* Unsafe function, we are changing arity here, it should be applied
    cautiously, since
    [let u = f] and we are chaning the arity of [f] it will affect
    the collection of [u]
    A typical use case is to pass an OCaml function to JS side as a callback (i.e, [@uncurry]) *)
let unsafe_adjust_to_arity =
  let empty_wrapper fn ~ap_info =
    let wrapper, new_fn =
      match fn with
      | Lam.Lvar _ | Lmutvar _
      | Lprim
          {
            primitive = Pfield (_, Fld_module _);
            args = [ (Lglobal_module _ | Lvar _ | Lmutvar _) ];
            _;
          } ->
          (None, fn)
      | _ ->
          let partial_arg = Ident.create L.partial_arg in
          (Some partial_arg, Lam.var partial_arg)
    in
    let cont =
      Lam.function_ ~attr:Lambda.default_function_attribute ~arity:0 ~params:[]
        ~body:(Lam.apply new_fn [ Lam.unit ] ap_info)
    in
    match wrapper with
    | None -> cont
    | Some partial_arg -> Lam.let_ Strict partial_arg fn cont
  in
  fun ~loc ~(to_ : int) ?(from : int option) (fn : Lam.t) ->
    let ap_info =
      { Lam.ap_loc = loc; ap_inlined = Default_inline; ap_status = App_na }
    in
    match (from, fn) with
    | Some 0, _ | None, Lfunction { arity = 0; _ } ->
        (* Curry consumes one OCaml argument even at runtime arity zero. A
           zero-argument callback must supply unit rather than forward any
           extra JavaScript arguments to default or rest parameters. *)
        if to_ = 0 then empty_wrapper fn ~ap_info
        else transform_under_supply to_ ap_info fn []
    | Some from, _ | None, Lfunction { arity = from; _ } -> (
        if from = to_ then fn
        else if to_ = 0 then
          match fn with
          | Lfunction { params = [ param ]; body; _ } ->
              Lam.function_ ~arity:0 ~attr:Lambda.default_function_attribute
                ~params:[]
                ~body:(Lam.let_ Alias param Lam.unit body)
              (* could be only introduced by
               {[ Pjs_fn_make 0 ]} <-
               {[ fun [@u] () -> .. ]}
            *)
          | _ -> empty_wrapper fn ~ap_info
        else if to_ > from then
          match fn with
          | Lfunction { params; body; _ } ->
              (* {[fun x -> f]} ->
               {[ fun x y -> f y ]}
            *)
              let extra_args =
                List.init ~len:(to_ - from) ~f:(fun _ ->
                    Ident.create_local L.param)
              in
              Lam.function_ ~attr:Lambda.default_function_attribute ~arity:to_
                ~params:(List.append params extra_args)
                ~body:(Lam.apply body (var_args extra_args) ap_info)
          | _ -> (
              let arity = to_ in
              let extra_args =
                List.init ~len:to_ ~f:(fun _ -> Ident.create_local L.param)
              in
              let wrapper, new_fn =
                match fn with
                | Lvar _ | Lmutvar _
                | Lprim
                    {
                      primitive = Pfield (_, Fld_module _);
                      args = [ (Lglobal_module _ | Lvar _ | Lmutvar _) ];
                      _;
                    } ->
                    (None, fn)
                | _ ->
                    let partial_arg = Ident.create L.partial_arg in
                    (Some partial_arg, Lam.var partial_arg)
              in
              let cont =
                Lam.function_ ~arity ~attr:Lambda.default_function_attribute
                  ~params:extra_args
                  ~body:
                    (let first_args, rest_args =
                       split_at_arity extra_args from
                     in
                     Lam.apply
                       (Lam.apply new_fn (var_args first_args)
                          { ap_info with ap_status = App_infer_full })
                       (var_args rest_args) ap_info)
              in
              match wrapper with
              | None -> cont
              | Some partial_arg -> Lam.let_ Strict partial_arg fn cont)
        else
          (* add3  --adjust to arity 1 ->
           fun x -> (fun y z -> add3 x y z )

           [fun x y z -> f x y z ]
           [fun x -> [fun y z -> f x y z ]]
           This is okay if the function is not held by other..
        *)
          match fn with
          | Lfunction { params; body; _ }
          (* TODO check arity = List.length params in debug mode *) ->
              let arity = to_ in
              let extra_outer_args, extra_inner_args =
                split_at_arity params arity
              in
              Lam.function_ ~arity ~attr:Lambda.default_function_attribute
                ~params:extra_outer_args
                ~body:
                  (Lam.function_ ~arity:(from - to_)
                     ~attr:Lambda.default_function_attribute
                     ~params:extra_inner_args ~body)
          | _ -> (
              let extra_outer_args =
                List.init ~len:to_ ~f:(fun _ -> Ident.create_local L.param)
              in
              let wrapper, new_fn =
                match fn with
                | Lvar _ | Lmutvar _
                | Lprim
                    {
                      primitive = Pfield (_, Fld_module _);
                      args = [ (Lglobal_module _ | Lvar _ | Lmutvar _) ];
                      _;
                    } ->
                    (None, fn)
                | _ ->
                    let partial_arg = Ident.create L.partial_arg in
                    (Some partial_arg, Lam.var partial_arg)
              in
              let cont =
                Lam.function_ ~arity:to_ ~params:extra_outer_args
                  ~attr:Lambda.default_function_attribute
                  ~body:
                    (let arity = from - to_ in
                     let extra_inner_args =
                       List.init ~len:arity ~f:(fun _ ->
                           Ident.create_local L.param)
                     in
                     Lam.function_ ~arity ~params:extra_inner_args
                       ~attr:Lambda.default_function_attribute
                       ~body:
                         (Lam.apply new_fn
                            (append_var_params extra_outer_args extra_inner_args)
                            { ap_info with ap_status = App_infer_full }))
              in
              match wrapper with
              | None -> cont
              | Some partial_arg -> Lam.let_ Strict partial_arg fn cont))
    | None, _ -> (
        (* In this case [fn] is not [Lfunction], otherwise we would get [arity] *)
        match to_ with
        | 0 -> empty_wrapper fn ~ap_info
        | _ -> transform_under_supply to_ ap_info fn [])

(* | _ ->
   let partial_arg = Ext_ident.create Literals.partial_arg in
   Lam.let_ Strict partial_arg fn
    (let arity = to_ in
     let extra_args = Ext_list.init arity (fun _ -> Ident.create L.param) in
     Lam.function_ ~arity ~kind:Curried ~params:extra_args
       ~body:(Lam.apply fn (Ext_list.map Lam.var extra_args ) loc Lam.App_na )
    ) *)

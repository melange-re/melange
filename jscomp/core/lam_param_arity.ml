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

type call_sites = Escaped | Arguments of (Ident.t * Lam.t list) list

type inference = {
  param : Ident.t;
  mutable arguments : query list;
  mutable pending : int;
  mutable unknown : int;
  mutable resolved : bool;
}

and query = Argument of argument | Branches of query list

and argument = {
  entry : inference;
  lam : Lam.t;
  mutable arity : Lam_arity.t;
  mutable queued : bool;
  mutable dependencies : Ident.Set.t;
}

let infer =
  let parameter_arguments (meta : Lam_stats.t) (lam : Lam.t) =
    let usages = Ident.Hashtbl.create 17 in
    let bind id (arg : Lam.t) =
      match arg with
      | Lfunction { params = _ :: _ as params; _ } ->
          Ident.Hashtbl.replace usages ~key:id
            ~data:
              (if
                 Ident.Set.mem id meta.export_idents
                 || Ident.Hashtbl.mem usages id
               then Escaped
               else Arguments (List.map params ~f:(fun param -> (param, []))))
      | _ -> ()
    in
    let use id ~f =
      match Ident.Hashtbl.find_opt usages id with
      | Some (Arguments arguments) ->
          Ident.Hashtbl.replace usages ~key:id ~data:(f arguments)
      | Some Escaped | None -> ()
    in
    let rec add_call arguments (args : Lam.t list) =
      match (arguments, args) with
      | [], _ -> Arguments []
      | _ :: _, [] -> Escaped
      | (param, passed) :: arguments, arg :: args -> (
          match add_call arguments args with
          | Arguments rest ->
              let passed =
                match arg with
                | Lvar id when Ident.same id param -> passed
                | _ -> arg :: passed
              in
              Arguments ((param, passed) :: rest)
          | Escaped -> Escaped)
    in
    let rec visit (lam : Lam.t) =
      match lam with
      | Lvar id -> use id ~f:(fun _ -> Escaped)
      | Lapply { ap_func = Lvar id; ap_args; _ } ->
          use id ~f:(fun arguments -> add_call arguments ap_args);
          List.iter ~f:visit ap_args
      | Llet (_, id, arg, _) ->
          bind id arg;
          Lam_iter.iter lam ~f:visit
      | Lletrec (bindings, _) ->
          List.iter ~f:(fun (id, arg) -> bind id arg) bindings;
          Lam_iter.iter lam ~f:visit
      | _ -> Lam_iter.iter lam ~f:visit
    in
    visit lam;
    Ident.Hashtbl.fold usages ~init:[] ~f:(fun ~key:_ ~data acc ->
        match data with
        | Arguments arguments ->
            List.fold_right arguments ~init:acc ~f:(fun (param, args) acc ->
                match args with
                | [] -> acc
                | first :: rest -> (param, first, rest) :: acc)
        | Escaped -> acc)
  in
  let resolve (meta : Lam_stats.t) xs =
    let pending = Stdlib.Queue.create () in
    let dependents = Ident.Hashtbl.create 17 in
    let enqueue argument =
      if not (argument.entry.resolved || argument.queued) then (
        argument.queued <- true;
        argument.entry.pending <- argument.entry.pending + 1;
        Stdlib.Queue.add argument pending)
    in
    let rec query entry lam =
      let branch lambdas = Branches (List.map lambdas ~f:(query entry)) in
      let cases default lambdas =
        match default with
        | None -> branch lambdas
        | Some lam -> branch (lam :: lambdas)
      in
      match Lam.result_expression lam with
      | Lifthenelse (_, first, second)
      | Lstaticcatch (first, _, second)
      | Ltrywith (first, _, second) ->
          branch [ first; second ]
      | Lswitch (_, { sw_failaction; sw_consts; sw_blocks; _ })
        when sw_failaction <> None || sw_consts <> [] || sw_blocks <> [] ->
          cases sw_failaction
            (List.map (List.append sw_consts sw_blocks) ~f:snd)
      | Lstringswitch (_, branches, default)
        when default <> None || branches <> [] ->
          cases default (List.map branches ~f:snd)
      | lam ->
          let argument =
            {
              entry;
              lam;
              arity = Lam_arity.na;
              queued = false;
              dependencies = Ident.Set.empty;
            }
          in
          entry.unknown <- entry.unknown + 1;
          enqueue argument;
          Argument argument
    in
    let rec arity = function
      | Argument argument -> argument.arity
      | Branches [] -> Lam_arity.na
      | Branches (first :: rest) ->
          List.fold_left rest ~init:(arity first)
            ~f:(fun (acc : Lam_arity.t) branch ->
              match (acc, arity branch) with
              | Arity_info (xs, tail), Arity_info (ys, tail2) ->
                  Lam_arity.merge_arities xs ys tail tail2
              | _ -> Lam_arity.na)
    in
    List.iter xs ~f:(fun (param, first, args) ->
        let entry =
          { param; arguments = []; pending = 0; unknown = 0; resolved = false }
        in
        (* Track branch results independently, preserving their merge grouping.
           Learning one arity must not rescan already known switch branches. *)
        entry.arguments <- List.map (first :: args) ~f:(query entry));
    while not (Stdlib.Queue.is_empty pending) do
      let argument = Stdlib.Queue.take pending in
      argument.queued <- false;
      let entry = argument.entry in
      entry.pending <- entry.pending - 1;
      if not entry.resolved then (
        let inferred, dependencies =
          Lam_arity_analysis.get_arity_with_dependencies meta argument.lam
        in
        (match (argument.arity, inferred) with
        | Arity_na, Arity_info _ -> entry.unknown <- entry.unknown - 1
        | Arity_info _, Arity_na -> entry.unknown <- entry.unknown + 1
        | _ -> ());
        argument.arity <- inferred;
        (* A dependency change invalidates only this argument, not all calls
           of the same parameter. Track dependencies of known prefixes too:
           their result arities can become more precise while others wait. *)
        Ident.Set.iter
          ~f:(fun id ->
            if not (Ident.Set.mem id argument.dependencies) then (
              argument.dependencies <- Ident.Set.add id argument.dependencies;
              let waiting =
                match Ident.Hashtbl.find_opt dependents id with
                | Some waiting -> waiting
                | None -> []
              in
              Ident.Hashtbl.replace dependents ~key:id
                ~data:(argument :: waiting)))
          dependencies;
        (* Merge once, after every argument is known and all queued updates
           for this parameter have run. This also avoids using stale prefixes. *)
        if entry.unknown = 0 && entry.pending = 0 then (
          let arity = arity (Branches entry.arguments) in
          entry.resolved <- true;
          match arity with
          | Arity_na | Arity_info ([], _) -> ()
          | Arity_info (_ :: _, _) -> (
              Ident.Hashtbl.replace meta.ident_tbl ~key:entry.param
                ~data:(Parameter arity);
              match Ident.Hashtbl.find_opt dependents entry.param with
              | None -> ()
              | Some waiting ->
                  Ident.Hashtbl.remove dependents entry.param;
                  List.iter waiting ~f:enqueue)))
    done
  in
  fun (meta : Lam_stats.t) (lam : Lam.t) ->
    resolve meta (parameter_arguments meta lam)

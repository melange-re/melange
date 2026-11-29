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
  first : Lam.t;
  args : Lam.t list;
  mutable queued : bool;
  mutable resolved : bool;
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
    let enqueue entry =
      if not (entry.resolved || entry.queued) then (
        entry.queued <- true;
        Stdlib.Queue.add entry pending)
    in
    List.iter xs ~f:(fun (param, first, args) ->
        enqueue
          {
            param;
            first;
            args;
            queued = false;
            resolved = false;
            dependencies = Ident.Set.empty;
          });
    while not (Stdlib.Queue.is_empty pending) do
      let entry = Stdlib.Queue.take pending in
      entry.queued <- false;
      if not entry.resolved then
        let dependencies = ref Ident.Set.empty in
        let get_arity arg =
          let arity, unknown =
            Lam_arity_analysis.get_arity_with_dependencies meta arg
          in
          dependencies := Ident.Set.union unknown !dependencies;
          arity
        in
        let arity =
          List.fold_left entry.args ~init:(get_arity entry.first)
            ~f:(fun (arity : Lam_arity.t) arg ->
              match arity with
              | Arity_na -> arity
              | Arity_info (xs, tail) -> (
                  match get_arity arg with
                  | Arity_na -> Lam_arity.na
                  | Arity_info (ys, tail2) ->
                      Lam_arity.merge_arities xs ys tail tail2))
        in
        match arity with
        | Arity_na ->
            (* Retry only when an unknown arity that this query read changes.
               Register each dependency once, even if another one wakes us. *)
            Ident.Set.iter
              ~f:(fun id ->
                if not (Ident.Set.mem id entry.dependencies) then (
                  entry.dependencies <- Ident.Set.add id entry.dependencies;
                  let waiting =
                    match Ident.Hashtbl.find_opt dependents id with
                    | Some waiting -> waiting
                    | None -> []
                  in
                  Ident.Hashtbl.replace dependents ~key:id
                    ~data:(entry :: waiting)))
              !dependencies
        | Arity_info ([], _) -> entry.resolved <- true
        | Arity_info (_ :: _, _) -> (
            entry.resolved <- true;
            Ident.Hashtbl.replace meta.ident_tbl ~key:entry.param
              ~data:(Parameter arity);
            match Ident.Hashtbl.find_opt dependents entry.param with
            | None -> ()
            | Some waiting ->
                Ident.Hashtbl.remove dependents entry.param;
                List.iter waiting ~f:enqueue)
    done
  in
  fun (meta : Lam_stats.t) (lam : Lam.t) ->
    resolve meta (parameter_arguments meta lam)

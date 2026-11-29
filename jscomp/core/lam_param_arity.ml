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
  mutable root : query option;
  mutable pending : int;
  mutable resolved : bool;
}

and query = {
  entry : inference;
  kind : query_kind;
  mutable parent : query option;
  mutable arity : Lam_arity.t;
  mutable queued : bool;
  mutable dependencies : Ident.Set.t;
}

and query_kind =
  | Expression of Lam.t
  | Merge of query * query
  | Application of query * int
  | Function of int * query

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
    let enqueue query =
      if not (query.entry.resolved || query.queued) then (
        query.queued <- true;
        query.entry.pending <- query.entry.pending + 1;
        Stdlib.Queue.add query pending)
    in
    let make entry kind =
      let query =
        {
          entry;
          kind;
          parent = None;
          arity = Lam_arity.na;
          queued = false;
          dependencies = Ident.Set.empty;
        }
      in
      let attach child = child.parent <- Some query in
      (match kind with
      | Expression _ -> ()
      | Application (callee, _) | Function (_, callee) -> attach callee
      | Merge (first, second) ->
          attach first;
          attach second);
      enqueue query;
      query
    in
    let merge entry first rest =
      List.fold_left rest ~init:first ~f:(fun first second ->
          make entry (Merge (first, second)))
    in
    let rec query entry lam =
      let branches lambdas =
        match List.map lambdas ~f:(query entry) with
        | [] -> make entry (Expression lam)
        | first :: rest -> merge entry first rest
      in
      let cases default lambdas =
        branches
          (match default with None -> lambdas | Some lam -> lam :: lambdas)
      in
      match Lam.result_expression lam with
      | Lapply { ap_func; ap_args; _ } ->
          make entry (Application (query entry ap_func, List.length ap_args))
      | Lfunction { arity; body; _ } ->
          make entry (Function (arity, query entry body))
      | Lifthenelse (_, first, second)
      | Lstaticcatch (first, _, second)
      | Ltrywith (first, _, second) ->
          branches [ first; second ]
      | Lswitch (_, { sw_failaction; sw_consts; sw_blocks; _ }) ->
          cases sw_failaction
            (List.map (List.append sw_consts sw_blocks) ~f:snd)
      | Lstringswitch (_, branches, default) ->
          cases default (List.map branches ~f:snd)
      | lam -> make entry (Expression lam)
    in
    List.iter xs ~f:(fun (param, first, args) ->
        let entry = { param; root = None; pending = 0; resolved = false } in
        let first = query entry first in
        let rest = List.map args ~f:(query entry) in
        entry.root <- Some (merge entry first rest));
    while not (Stdlib.Queue.is_empty pending) do
      let query = Stdlib.Queue.take pending in
      query.queued <- false;
      let entry = query.entry in
      entry.pending <- entry.pending - 1;
      if not entry.resolved then (
        let arity =
          match query.kind with
          | Expression lam ->
              let arity, dependencies =
                Lam_arity_analysis.get_arity_with_dependencies meta lam
              in
              Ident.Set.iter
                ~f:(fun id ->
                  if not (Ident.Set.mem id query.dependencies) then (
                    query.dependencies <- Ident.Set.add id query.dependencies;
                    let waiting =
                      match Ident.Hashtbl.find_opt dependents id with
                      | Some waiting -> waiting
                      | None -> []
                    in
                    Ident.Hashtbl.replace dependents ~key:id
                      ~data:(query :: waiting)))
                dependencies;
              arity
          | Application (callee, nargs) ->
              Lam_arity_analysis.apply_arity callee.arity nargs
          | Function (arity, body) -> Lam_arity.merge arity body.arity
          | Merge (first, second) -> (
              match (first.arity, second.arity) with
              | Arity_info (xs, tail), Arity_info (ys, tail2) ->
                  Lam_arity.merge_arities xs ys tail tail2
              | _ -> Lam_arity.na)
        in
        (* Recompute only parents whose inputs changed. Binary merges preserve
           branch grouping and stop propagation when a common prefix is stable. *)
        if arity <> query.arity then (
          query.arity <- arity;
          Option.iter query.parent ~f:enqueue);
        (* A known callee prefix need not imply a known application result.
           Resolve from the root only after all queued refinements have run. *)
        if entry.pending = 0 then
          let root =
            match entry.root with Some root -> root | None -> assert false
          in
          match root.arity with
          | Arity_na -> ()
          | Arity_info ([], _) -> entry.resolved <- true
          | Arity_info (_ :: _, _) -> (
              entry.resolved <- true;
              Ident.Hashtbl.replace meta.ident_tbl ~key:entry.param
                ~data:(Parameter root.arity);
              match Ident.Hashtbl.find_opt dependents entry.param with
              | None -> ()
              | Some waiting ->
                  Ident.Hashtbl.remove dependents entry.param;
                  List.iter waiting ~f:enqueue))
    done
  in
  fun (meta : Lam_stats.t) (lam : Lam.t) ->
    resolve meta (parameter_arguments meta lam)

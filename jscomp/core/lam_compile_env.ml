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

type env_value =
  | Ml of { id : Ident.t; cmj_load_info : Js_cmj_format.cmj_load_info }
  | External of Ident.t
      (** Also a js file, but this belong to third party we never load
          runtime/*.cmj *)

(*
   refer: [Env.find_pers_struct]
   [ find_in_path_uncap !load_path (name ^ ".cmi")]
*)

(** It stores module => env_value mapping *)
let cached_tbl : env_value Lam_module_ident.Hashtbl.t =
  Lam_module_ident.Hashtbl.create 31

type external_id_info = { is_relative : bool }

let external_id_tbl : external_id_info Ident.Hashtbl.t = Ident.Hashtbl.create 31

(* Several optimization passes can query the same module. *)
let missing_cmj_warnings : unit Lam_module_ident.Hashtbl.t =
  Lam_module_ident.Hashtbl.create 7

let available_units : bool String.Hashtbl.t = String.Hashtbl.create 17

let unit_available id =
  if not (Ident.global id) then true
  else
    let name = Ident.name id in
    match String.Hashtbl.find available_units name with
    | available -> available
    | exception Not_found ->
        let available = Js_cmj_format.unit_available name in
        String.Hashtbl.add available_units ~key:name ~data:available;
        available

let restrict_inline_dependencies ({ cmj_table } : Js_cmj_format.cmj_load_info) =
  let rec has_missing_dependency = function
    | Lam.Lglobal_module { id; _ } -> not (unit_available id)
    | lam -> Lam_iter.exists lam ~f:has_missing_dependency
  in
  let restrict_summary = function
    | Lam_call_summary.Direct_external { id; _ } when not (unit_available id) ->
        Lam_call_summary.Unknown
    | summary -> summary
  in
  let rec restrict_nested = function
    | Js_cmj_format.Call_summary summary ->
        Js_cmj_format.Call_summary (restrict_summary summary)
    | Call_summary_submodule summaries ->
        Call_summary_submodule (Array.map summaries ~f:restrict_nested)
  in
  let values =
    Array.map cmj_table.values
      ~f:(fun (value : Js_cmj_format.keyed_cmj_value) ->
        let persistent_closed_lambda =
          match value.persistent_closed_lambda with
          | Some (body, _) when has_missing_dependency body -> None
          | body -> body
        in
        {
          value with
          persistent_closed_lambda;
          call_summary = restrict_summary value.call_summary;
          nested_call_summary = restrict_nested value.nested_call_summary;
        })
  in
  { Js_cmj_format.cmj_table = { cmj_table with values } }

(* For each compilation we need reset to make it re-entrant *)
let reset () =
  Translmod.reset ();
  Js_config.no_export := false;
  (* This is needed in the playground since one no_export can make it true
     In the payground, it seems we need reset more states *)
  Lam_module_ident.Hashtbl.clear cached_tbl;
  Lam_module_ident.Hashtbl.clear missing_cmj_warnings;
  String.Hashtbl.clear available_units;
  Ident.Hashtbl.clear external_id_tbl

let register_external_id id module_name =
  Ident.Hashtbl.replace external_id_tbl ~key:id
    ~data:{ is_relative = Paths.is_relative_module_specifier module_name }

(** We should not provide "#moduleid" as output
    since when we print it in the end, it will
    be escaped quite ugly *)
let add_js_module
    (hint_name : Melange_ffi.External_ffi_types.Module_bind_name.t) module_name
    ~default ~dynamic_import =
  let lam_module_ident : Lam_module_ident.t =
    let module_id =
      let local_name =
        match hint_name with
        | Phint_name hint_name ->
            (* make sure the module name is capitalized
               TODO: maybe a warning if the user hint is not good *)
            String.capitalize_ascii hint_name
        | Phint_nothing -> Modulename.js_id_name_of_hint_name module_name
      in
      Ident.create_local local_name
    in
    Lam_module_ident.external_ module_id ~dynamic_import ~name:module_name
      ~default
  in
  match Lam_module_ident.Hashtbl.find_opt cached_tbl lam_module_ident with
  | Some (Ml { id; cmj_load_info = _ }) -> id
  | Some (External id) ->
      register_external_id id module_name;
      id
  | None ->
      let module_id = lam_module_ident.id in
      Lam_module_ident.Hashtbl.replace cached_tbl ~key:lam_module_ident
        ~data:(External module_id);
      register_external_id module_id module_name;
      module_id

let query_external_id_info ~dynamic_import (module_id : Ident.t) name =
  let oid = Lam_module_ident.of_ml ~dynamic_import module_id in
  match Lam_module_ident.Hashtbl.find_opt cached_tbl oid with
  | Some (Ml { cmj_load_info = { cmj_table; _ }; id = _ }) ->
      Some (Js_cmj_format.query_by_name cmj_table name)
  | Some (External _) -> assert false
  | None -> (
      match Js_cmj_format.load_unit (Ident.name module_id) with
      | Ok cmj_load_info ->
          let ({ Js_cmj_format.cmj_table } as cmj_load_info) =
            restrict_inline_dependencies cmj_load_info
          in
          Lam_module_ident.Hashtbl.replace cached_tbl ~key:oid
            ~data:(Ml { cmj_load_info; id = module_id });
          Some (Js_cmj_format.query_by_name cmj_table name)
      | Error (Js_cmj_format.Missing_cmj unit_name) ->
          if
            !Js_config.cross_module_inline
            && not (Lam_module_ident.Hashtbl.mem missing_cmj_warnings oid)
          then (
            Lam_module_ident.Hashtbl.replace missing_cmj_warnings ~key:oid
              ~data:();
            Location.prerr_warning Location.none
              (Warnings.Inlining_impossible
                 (Printf.sprintf
                    "missing CMJ file for module %s; continuing without \
                     cross-module optimization"
                    unit_name)));
          None
      | Error (Js_cmj_format.Cannot_load_cmj exn) -> raise exn)

let external_id_is_relative id =
  match Ident.Hashtbl.find external_id_tbl id with
  | { is_relative } -> Some is_relative
  | exception Not_found -> None

let resolve_external_call_summary ~dynamic_import ident name ~arity:direct_arity
    =
  let direct_external arity ~relocatable =
    Lam_call_summary.Direct_external
      { dynamic_import; id = ident; name; arity; relocatable }
  in
  match external_id_is_relative ident with
  | Some is_relative -> (
      match direct_arity with
      | Some arity -> direct_external arity ~relocatable:(not is_relative)
      | None -> Lam_call_summary.Unknown)
  | None -> (
      match query_external_id_info ~dynamic_import ident name with
      | Some { arity; call_summary; _ } -> (
          if not (Lam_call_summary.is_unknown call_summary) then call_summary
          else
            match arity with
            | Single arity when not (Lam_arity.first_arity_na arity) ->
                direct_external arity ~relocatable:true
            | Single _ | Submodule _ -> Lam_call_summary.Unknown)
      | None -> Lam_call_summary.Unknown)

let is_relative_external_id id =
  match external_id_is_relative id with
  | Some true -> true
  | Some false | None -> false

let rec lambda_is_relocatable (lam : Lam.t) =
  match lam with
  | Lglobal_module { id; dynamic_import = _ } ->
      not (is_relative_external_id id)
  | Lprim { primitive; _ } when not (Lam_primitive.is_relocatable primitive) ->
      false
  | _ ->
      not (Lam_iter.exists lam ~f:(fun lam -> not (lambda_is_relocatable lam)))

let get_dependency_info_from_cmj (module_id : Lam_module_ident.t) :
    Js_packages_info.t * Js_packages_info.file_case =
  let cmj_load_info =
    match Lam_module_ident.Hashtbl.find_opt cached_tbl module_id with
    | Some (Ml { cmj_load_info; id = _ }) -> cmj_load_info
    | Some (External _) ->
        (* called by {!Js_name_of_module_id.string_of_module_id}.
           cannot be External *)
        assert false
    | None -> (
        match module_id.kind with
        | Runtime | External _ -> assert false
        | Ml ->
            let cmj_load_info =
              Js_cmj_format.load_unit_exn (Lam_module_ident.name module_id)
              |> restrict_inline_dependencies
            in
            Lam_module_ident.Hashtbl.replace cached_tbl ~key:module_id
              ~data:(Ml { cmj_load_info; id = module_id.id });
            cmj_load_info)
  in
  let cmj_table = cmj_load_info.cmj_table in
  (cmj_table.package_spec, cmj_table.case)

(* Conservative interface *)
let is_pure_module (oid : Lam_module_ident.t) =
  match oid.kind with
  | Runtime -> true
  | External _ -> false
  | Ml -> (
      match Lam_module_ident.Hashtbl.find_opt cached_tbl oid with
      | Some (Ml { cmj_load_info = { cmj_table; _ }; id = _ }) -> cmj_table.pure
      | Some (External _) -> false
      | None -> (
          match Js_cmj_format.load_unit (Lam_module_ident.name oid) with
          | Ok cmj_load_info ->
              Lam_module_ident.Hashtbl.replace cached_tbl ~key:oid
                ~data:(Ml { cmj_load_info; id = oid.id });
              cmj_load_info.cmj_table.pure
          | Error (Js_cmj_format.Missing_cmj _) -> false
          | Error (Js_cmj_format.Cannot_load_cmj exn) -> raise exn))

let add = Lam_module_ident.Hash_set.add

let cached_env_value_is_pure = function
  | Ml { cmj_load_info = { cmj_table; _ }; id = _ } -> cmj_table.pure
  | External _ -> false

let populate_required_modules extras
    (hard_dependencies : Lam_module_ident.Hash_set.t) =
  Lam_module_ident.Hashtbl.iter cached_tbl ~f:(fun ~key:id ~data ->
      if not (cached_env_value_is_pure data) then add hard_dependencies id);
  Lam_module_ident.Hash_set.iter extras ~f:(fun id ->
      if not (is_pure_module id) then add hard_dependencies id)

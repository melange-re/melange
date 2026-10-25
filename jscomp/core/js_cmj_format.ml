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

type arity =
  | Single of Lam_arity.t
  | Submodule of arity array
  | Functor of { arity : Lam_arity.t; result : arity array }

type nested_call_summary =
  | Call_summary of Lam_call_summary.t
  | Call_summary_submodule of nested_call_summary array

(* TODO: add a magic number *)
type cmj_value = {
  arity : arity;
  persistent_closed_lambda : (Lam.t * Lam_var_stats.t Ident.Map.t) option;
      (** Either constant or closed functor *)
  call_summary : Lam_call_summary.t;
  nested_call_summary : nested_call_summary;
}

let single_na = Single Lam_arity.na

let call_arity = function
  | Single arity | Functor { arity; _ } -> arity
  | Submodule _ -> Lam_arity.na

let call_summary_unknown = Call_summary Lam_call_summary.Unknown

type keyed_cmj_value = {
  name : string;
  arity : arity;
  persistent_closed_lambda : (Lam.t * Lam_var_stats.t Ident.Map.t) option;
  call_summary : Lam_call_summary.t;
  nested_call_summary : nested_call_summary;
}

type t = {
  values : keyed_cmj_value array;
  pure : bool;
  package_spec : Js_packages_info.t;
  case : Js_packages_info.file_case;
  delayed_program : J.deps_program;
}

let to_sorted_array_with_f_seq ~(f : String.Map.key -> 'a -> 'b)
    (m : 'a String.Map.t) : 'b array =
  let len = String.Map.cardinal m in
  let arr = Array.make len (Obj.magic 0) in
  (* temporary placeholder *)
  let i = ref 0 in
  String.Map.to_seq m
  |> Seq.iter (fun (k, v) ->
      Array.unsafe_set arr !i (f k v);
      incr i);
  arr

let make ~(values : cmj_value String.Map.t) ~effect_ ~package_spec ~case
    ~delayed_program : t =
  {
    values =
      to_sorted_array_with_f_seq values ~f:(fun k (v : cmj_value) ->
          {
            name = k;
            arity = v.arity;
            persistent_closed_lambda = v.persistent_closed_lambda;
            call_summary = v.call_summary;
            nested_call_summary = v.nested_call_summary;
          });
    pure = effect_ = None;
    package_spec;
    case;
    delayed_program;
  }

(* Serialization .. *)
let marshal_header_size = 16

(* Keep the primary marshalled record unchanged: readers predating source maps
   ignore the optional, versioned trailer. *)
let source_map_magic = "\nMELANGE_SOURCE_MAP_V1\n"

let source_snapshots name (v : t) =
  let filenames = ref String.Set.empty in
  let iter =
    {
      Js_record_iter.super with
      expression =
        (fun self (e : J.expression) ->
          Option.iter e.loc ~f:(fun (loc : Location.t) ->
              let name = loc.loc_start.pos_fname in
              if name <> "" && name <> "_none_" then
                filenames := String.Set.add name !filenames);
          Js_record_iter.super.expression self e);
    }
  in
  iter.block iter v.delayed_program.program.block;
  Js_source_map.capture ~source_dir:(Filename.dirname name)
    (String.Set.elements !filenames)

let from_file_exn name : t =
  let s = Io.read_file_exn name in
  let _digest = Digest.substring s 0 marshal_header_size in
  let cmj = Marshal.from_string s marshal_header_size in
  (if !Js_config.source_map <> None then
     let offset =
       marshal_header_size
       + Marshal.total_size (Bytes.unsafe_of_string s) marshal_header_size
     in
     let magic_length = String.length source_map_magic in
     if
       String.length s >= offset + magic_length
       && String.sub s ~pos:offset ~len:magic_length = source_map_magic
     then
       Js_source_map.register ~source_dir:(Filename.dirname name)
         (Marshal.from_string s (offset + magic_length)));
  cmj

let from_file name : (t, exn) result =
  match from_file_exn name with cmj -> Ok cmj | exception exn -> Error exn

(* This may cause some build system always rebuild
   maybe should not be turned on by default *)
let to_file =
  let for_sure_not_changed name header =
    match Sys.file_exists name with
    | true ->
        let holder =
          Io.with_file_in_fd name ~f:(fun fd ->
              let buf = Bytes.create marshal_header_size in
              let _len = Unix.read fd buf 0 marshal_header_size in
              Bytes.unsafe_to_string buf)
        in
        String.equal holder header
    | false -> false
  in
  fun name (v : t) ->
    let s = Marshal.to_string v [] in
    let s =
      match !Js_config.source_map with
      | None -> s
      | Some _ ->
          s ^ source_map_magic ^ Marshal.to_string (source_snapshots name v) []
    in
    let cur_digest = Digest.string s in
    let header = cur_digest in
    if not (for_sure_not_changed name header) then
      Io.write_filev_exn name [ header; s ]

let keyComp (a : string) b = String.compare a b.name

let not_found key =
  {
    name = key;
    arity = single_na;
    persistent_closed_lambda = None;
    call_summary = Lam_call_summary.Unknown;
    nested_call_summary = call_summary_unknown;
  }

let get_result midVal =
  match midVal.persistent_closed_lambda with
  | Some
      ( Lconst
          (Const_js_null | Const_js_undefined _ | Const_js_true | Const_js_false),
        _ )
  | None ->
      midVal
  | Some _ ->
      if !Js_config.cross_module_inline then midVal
      else { midVal with persistent_closed_lambda = None }

let rec binarySearchAux arr lo hi (key : string) =
  let mid = (lo + hi) / 2 in
  let midVal = Array.unsafe_get arr mid in
  let c = keyComp key midVal in
  if c = 0 then get_result midVal
  else if c < 0 then
    (*  a[lo] =< key < a[mid] <= a[hi] *)
    if hi = mid then
      let loVal = Array.unsafe_get arr lo in
      if loVal.name = key then get_result loVal else not_found key
    else binarySearchAux arr lo mid key
  else if
    (*  a[lo] =< a[mid] < key <= a[hi] *)
    lo = mid
  then
    let hiVal = Array.unsafe_get arr hi in
    if hiVal.name = key then get_result hiVal else not_found key
  else binarySearchAux arr mid hi key

let binarySearch (sorted : keyed_cmj_value array) (key : string) :
    keyed_cmj_value =
  let len = Array.length sorted in
  if len = 0 then not_found key
  else
    let lo = Array.unsafe_get sorted 0 in
    let c = keyComp key lo in
    if c < 0 then not_found key
    else
      let hi = Array.unsafe_get sorted (len - 1) in
      let c2 = keyComp key hi in
      if c2 > 0 then not_found key else binarySearchAux sorted 0 (len - 1) key

(* FIXME: better error message when ocamldep
   gets self-cycle *)
let query_by_name (cmj_table : t) name : keyed_cmj_value =
  let values = cmj_table.values in
  binarySearch values name

type cmj_load_info = {
  cmj_table : t;
      (* TODO(anmonteiro): re-enable for es6-global support *)
      (* package_path : path; *)
      (* Note it is the package path we want
         for ES6_global module spec
         Maybe we can employ package map in the future
      *)
}

type load_error = Missing_cmj of string | Cannot_load_cmj of exn

let find_unit_file_exn unit_name =
  let file = Artifact_extension.append_extension unit_name Cmj in
  Misc.find_in_path_normalized (Load_path.get_path_list ()) file

let load_unit_exn unit_name =
  match find_unit_file_exn unit_name with
  | filename -> { cmj_table = from_file_exn filename }
  | exception Not_found -> Mel_exception.error (Cmj_not_found unit_name)

let load_unit unit_name : (cmj_load_info, load_error) result =
  match find_unit_file_exn unit_name with
  | filename -> (
      match from_file filename with
      | Ok cmj_table -> Ok { cmj_table }
      | Error exn -> Error (Cannot_load_cmj exn))
  | exception Not_found -> Error (Missing_cmj unit_name)

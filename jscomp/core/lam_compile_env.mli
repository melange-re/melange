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

(** Helper for global Ocaml module index into meaningful names  *)

val reset : unit -> unit

val register_local_js_binding : string -> unit
val is_local_js_binding : string -> bool
(** JavaScript names collected during Lambda conversion, cleared by [reset]. *)

val add_js_module :
  Melange_ffi.External_ffi_types.Module_bind_name.t ->
  string ->
  default:bool ->
  dynamic_import:bool ->
  Ident.t
(**
  [add_js_module hint_name module_name]
  Given a js module name and hint name, assign an id to it
  we also bookkeep it as [External] dependency.

  Note the complexity lies in that we should consolidate all
  same external dependencies into a single dependency.

  The strategy is that we first create a [Lam_module_ident.t]
  and  query it if already exists in [cache_tbl], if it already
  exists, we discard the freshly made one, and use the cached one,
  otherwise, use the freshly made one instead

  Invariant:
    any [id] as long as put in the [cached_tbl] should be always valid,
*)

(* The other dependencies are captured by querying
   either when [access] or when expansion,
   however such dependency can be removed after inlining etc.

   When we register such compile time dependency we classified
   it as
   Visit (ml), Builtin(built in js), External()

   For external, we never remove, we only consider
   remove dependency for Runtime and Visit, so
   when compile OCaml to Javascript, we only need
   pay attention to for those modules are actually used or not
*)

val query_external_id_info :
  dynamic_import:bool ->
  Ident.t ->
  string ->
  Js_cmj_format.keyed_cmj_value option
(** [query_external_id_info module_id name]

  Note: This function checks whether there's inlining information available for
  the lambda being compiled.

  The fallback case (deopt) happens in 2 scenarios:

    1. there's no inlining information available in the `.cmj` file
    2. there's no `.cmj` file available. This can happen if we're compiling a
    dune virtual library where one of the modules uses a binding from any of
    its virtual modules. Because we're programming against the interface file
    at this point, we must emit the deoptimized expression too. When
    cross-module optimization is enabled, this case emits warning 55. *)

val external_id_is_relative : Ident.t -> bool option
(** Returns [None] when the identifier is not a registered JS external module. *)

val resolve_external_call_summary :
  dynamic_import:bool ->
  Ident.t ->
  string ->
  arity:Lam_arity.t option ->
  Lam_call_summary.t

val relocatable_summary : Lam_call_summary.t -> Lam_call_summary.t
val primitive_is_relocatable : Lam_primitive.t -> bool
val lambda_is_relocatable : Lam.t -> bool
val is_pure_module : ?if_missing:bool -> Lam_module_ident.t -> bool

val get_dependency_info_from_cmj :
  Lam_module_ident.t -> Js_packages_info.t * Js_packages_info.file_case

(* The second argument is mostly from [runtime] modules
    will change the input [hard_dependencies]
    [populate_required_modules ~inline_constants extra hard_dependencies]
    [extra] maybe removed if it is pure and not in [hard_dependencies]
*)
val populate_required_modules :
  inline_constants:Import.Ident.Set.t ->
  Lam_module_ident.Hash_set.t -> Lam_module_ident.Hash_set.t -> unit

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
module External_arg_spec = Melange_ffi.External_arg_spec
module External_ffi_types = Melange_ffi.External_ffi_types

(* record pattern match complete checker *)

let variant_unwrap =
  let rec variant_can_unwrap_aux (row_fields : row_field list) : bool =
    match row_fields with
    | [] -> true
    | { prf_desc = Rtag (_, true, []); _ } :: rest ->
        variant_can_unwrap_aux rest
    | { prf_desc = Rtag (_, false, [ _ ]); _ } :: rest ->
        variant_can_unwrap_aux rest
    | _ :: _ -> false
  in
  fun (row_fields : row_field list) : bool ->
    match row_fields with
    | [] -> false (* impossible syntax *)
    | xs -> variant_can_unwrap_aux xs

(* TODO: [nolabel] is only used once turn Nothing into Unit, refactor later *)
let spec_of_ptyp ~(nolabel : bool) (ptyp : core_type) : External_arg_spec.t =
  let ptyp_desc = ptyp.ptyp_desc in
  let { Ast_attributes.Param_modifier.kind = spec; loc = modifier_loc } =
    Ast_attributes.iter_process_mel_param_modifier ptyp.ptyp_attributes
  in
  match spec with
  | Ignore -> Ignore
  | String -> (
      match ptyp_desc with
      | Ptyp_variant (row_fields, Closed, None) ->
          Ast_polyvar.map_row_fields_into_strings row_fields
            ~type_loc:ptyp.ptyp_loc ~modifier_loc
      | _ -> Error.err ~loc:ptyp.ptyp_loc Invalid_mel_string_type)
  | Int -> (
      match ptyp_desc with
      | Ptyp_variant (row_fields, Closed, None) ->
          Ast_polyvar.map_row_fields_into_ints row_fields
      | _ -> Error.err ~loc:ptyp.ptyp_loc Invalid_mel_int_type)
  | Spread -> (
      match ptyp_desc with
      | Ptyp_variant (row_fields, Closed, None) ->
          Ast_polyvar.map_row_fields_into_spread row_fields
      | _ -> Error.err ~loc:ptyp.ptyp_loc Invalid_mel_string_type)
  | Unwrap -> (
      match ptyp_desc with
      | Ptyp_variant (row_fields, Closed, _) when variant_unwrap row_fields ->
          (* Unwrap attribute can only be attached to things like
             `[a of a0 | b of b0]` *)
          Unwrap (Ast_polyvar.infer_mel_as row_fields)
      | _ -> Error.err ~loc:ptyp.ptyp_loc Invalid_mel_unwrap_type)
  | Uncurry opt_arity -> (
      let real_arity = Ast_core_type.get_uncurry_arity ptyp in
      match (opt_arity, real_arity) with
      | Some arity, None -> Fn_uncurry_arity arity
      | None, None -> Error.err ~loc:ptyp.ptyp_loc Cannot_infer_arity_by_syntax
      | None, Some arity -> Fn_uncurry_arity arity
      | Some arity, Some n ->
          if n <> arity then
            Error.err ~loc:ptyp.ptyp_loc
              (Inconsistent_arity { uncurry_attribute = arity; real = n })
          else Fn_uncurry_arity arity)
  | Nothing -> (
      match ptyp_desc with
      | Ptyp_constr ({ txt = Lident "unit"; _ }, []) ->
          if nolabel then Extern_unit else Nothing
      | Ptyp_variant (row_fields, Closed, None) ->
          Ast_polyvar.infer_mel_as row_fields
      | _ -> Nothing)

(* is_optional = false *)
let refine_arg_type ~(nolabel : bool) ~has_mel_send (ptyp : core_type) :
    External_arg_spec.t =
  match ptyp.ptyp_desc with
  | Ptyp_any -> (
      match Ast_attributes.iter_process_mel_as_cst ptyp.ptyp_attributes with
      | None -> spec_of_ptyp ~nolabel ptyp
      | Some cst ->
          (* (_[@as ])*)
          Mel_ast_invariant.warn_discarded_unused_attributes ~has_mel_send
            ptyp.ptyp_attributes;
          External_arg_spec.Arg_cst cst)
  | _ ->
      (* ([`a|`b] [@string]) *)
      spec_of_ptyp ~nolabel ptyp

let refine_obj_arg_type ~(nolabel : bool) (ptyp : core_type) :
    External_arg_spec.t =
  match ptyp.ptyp_desc with
  | Ptyp_any -> (
      match Ast_attributes.iter_process_mel_as_cst ptyp.ptyp_attributes with
      | None -> Error.err ~loc:ptyp.ptyp_loc Invalid_underscore_type_in_external
      | Some cst ->
          (* (_[@as ])*)
          Mel_ast_invariant.warn_discarded_unused_attributes
            ptyp.ptyp_attributes;
          External_arg_spec.Arg_cst cst)
  | _ ->
      (* ([`a|`b] [@string]) *)
      spec_of_ptyp ~nolabel ptyp

(* Given the type of argument, process its [mel.*] attribute and new type,
    The new type is currently used to reconstruct the external type
    and result type in [@@obj]
    They are not the same though, for example
    {[
      external f : hi:([ `hi | `lo ] [@string]) -> unit -> _ = "" [@@obj]
    ]}
    The result type would be [ hi:string ] *)
let get_opt_arg_type (ptyp : core_type) : External_arg_spec.t =
  match ptyp.ptyp_desc with
  | Ptyp_any ->
      (* (_[@as ])*)
      (* external f : ?x:_ -> y:int -> _ = "" [@@obj] is not allowed *)
      Error.err ~loc:ptyp.ptyp_loc Invalid_underscore_type_in_external
  | _ ->
      (* ([`a|`b] [@@string]) *)
      spec_of_ptyp ~nolabel:false ptyp

(*
   [@@module "react"]
   [@@module "react"]
   ---
   [@@module "@" "react"]
   [@@module "@" "react"]

   They should have the same module name

   TODO: we should emit an warning if we bind
   two external files to the same module name
*)

module External_attributes = struct
  type operation_attribute = New | Send | Set | Get | Set_index | Get_index

  type operation =
    | Value
    | New
    | Send
    | Send_new
    | Set
    | Get
    | Set_index
    | Get_index

  let operation_of_attribute (attribute : operation_attribute) : operation =
    match attribute with
    | New -> New
    | Send -> Send
    | Set -> Set
    | Get -> Get
    | Set_index -> Set_index
    | Get_index -> Get_index

  let pp_operation fmt t =
    let s =
      match t with
      | Value -> "value"
      | New -> "mel.new"
      | Send | Send_new -> "mel.send"
      | Set_index -> "mel.set_index"
      | Get_index -> "mel.get_index"
      | Set -> "mel.set"
      | Get -> "mel.get"
    in
    Format.pp_print_string fmt s

  let is_send = function Send | Send_new -> true | _ -> false

  type scopes = No_mel_scope | String_literals of string Nonempty_list.t

  type module_binding =
    | Import_from of External_ffi_types.External_module_name.t
    | Module_as_value of External_ffi_types.External_module_name.t

  type desc = {
    operation : operation;
    module_binding : module_binding option;
    variadic : bool; (* mutable *)
    scopes : scopes;
    return_wrapper : External_ffi_types.return_wrapper;
  }

  type t = Obj | External of desc

  let init =
    {
      operation = Value;
      module_binding = None;
      variadic = false;
      scopes = No_mel_scope;
      return_wrapper = Return_unset;
    }
end

let return_wrapper ~loc (txt : string) : External_ffi_types.return_wrapper =
  match txt with
  | "undefined_to_opt" -> Return_undefined_to_opt
  | "null_to_opt" -> Return_null_to_opt
  | "nullable" | "null_undefined_to_opt" -> Return_null_undefined_to_opt
  | "identity" -> Return_identity
  | _ -> Error.err ~loc Not_supported_directive_in_mel_return

(* The processed attributes will be dropped *)
let parse_external_attributes =
  (* : attribute list * external_desc *)
  let exception Not_handled_external_attribute in
  let parse_import_attributes ~loc payload =
    let invalid () =
      Location.raise_errorf ~loc
        "`[%@mel.import_attributes]' expects a list of string pairs"
    in
    let string e =
      match e.pexp_desc with
      | Pexp_constant (Pconst_string (s, _, _)) -> s
      | _ -> invalid ()
    in
    let rec pairs e =
      match e.pexp_desc with
      | Pexp_construct ({ txt = Lident "[]"; _ }, None) -> []
      | Pexp_construct
          ( { txt = Lident "::"; _ },
            Some { pexp_desc = Pexp_tuple [ head; tail ]; _ } ) -> (
          match head.pexp_desc with
          | Pexp_tuple [ key; value ] ->
              (string key, string value) :: pairs tail
          | _ -> invalid ())
      | _ -> invalid ()
    in
    let attributes =
      match Ast_payload.as_expression payload with
      | Some expression -> pairs expression
      | None -> invalid ()
    in
    let sorted =
      List.sort attributes ~cmp:(fun (a, _) (b, _) -> String.compare a b)
    in
    let rec check = function
      | (a, _) :: (b, _) :: _ when String.equal a b ->
          Location.raise_errorf ~loc "Duplicate import attribute %S" a
      | _ :: rest -> check rest
      | [] -> ()
    in
    check sorted;
    sorted
  in
  let check_name ~loc attr_name payload =
    match payload with
    | PStr [] -> ()
    | _ -> (
        match Ast_payload.is_single_string payload with
        | Some _ ->
            Location.raise_errorf ~loc
              "`[%@%s]' doesn't expect an attribute payload" attr_name
        | None -> Location.raise_errorf ~loc "Invalid payload")
  in
  let conflict_with_new ~loc =
    Error.err ~loc
      (Conflict_ffi_attribute
         "Found an attribute that can't be used with `@mel.new'")
  in
  let assign_operation ~loc (st : External_attributes.desc)
      (attribute : External_attributes.operation_attribute) =
    match (st.operation, attribute) with
    | Value, attribute ->
        {
          st with
          operation = External_attributes.operation_of_attribute attribute;
        }
    | New, New | Send_new, New -> st
    | New, Send | Send, New -> { st with operation = Send_new }
    | New, (Set | Get | Set_index | Get_index)
    | (Set | Get | Set_index | Get_index), New ->
        conflict_with_new ~loc
    | st_operation, attribute ->
        Error.err ~loc
          (Conflict_ffi_attribute
             (Format.asprintf
                "`[%@%a]' and `[%@%a]' can't be specified at the same time"
                External_attributes.pp_operation st_operation
                External_attributes.pp_operation
                (External_attributes.operation_of_attribute attribute)))
  in
  let assign_module_binding ~loc (st : External_attributes.desc)
      (module_binding : External_attributes.module_binding) =
    match (st.module_binding, module_binding) with
    | None, _
    | Some (Import_from _), Import_from _
    | Some (Module_as_value _), Module_as_value _ ->
        { st with module_binding = Some module_binding }
    | Some (Import_from _), Module_as_value _
    | Some (Module_as_value _), Import_from _ ->
        Error.err ~loc
          (Conflict_ffi_attribute
             "`@mel.module' can't be specified both with and without a payload")
  in
  fun ~loc
    (prim_name_check : string)
    (prim_name_or_pval_prim : string Lazy.t)
    (prim_attributes : attribute list)
  ->
    (* shared by `[@@val]`, `[@@send]`,
     `[@@set]`, `[@@get]` , `[@@new]`
     `[@@mel.send.pipe]` does not use it
  *)
    let import_attributes = ref None in
    let attrs, st, mk_obj =
      List.fold_left
        ~f:(fun
            (attrs, st, mk_obj)
            ({
               attr_name = { txt; loc = _ };
               attr_payload = payload;
               attr_loc = loc;
             } as attr)
          ->
          (* TODO(anmonteiro): re-enable when we enable gentype *)
          (*
      if txt = Literals.gentype_import then
        let bundle =
          let input_name = !Ocaml_common.Location.input_name in
          "./"
          ^ Filename.remove_extension (Filename.basename input_name)
          ^ ".gen"
        in
        ( attr :: attrs,
          {
            st with
            external_module_name =
              Some { bundle; module_bind_name = Phint_nothing };
          } )
      else *)
          try
            let st, mk_obj =
              match txt with
              | "mel.import_attributes" ->
                  if Option.is_some !import_attributes then
                    Location.raise_errorf ~loc
                      "Duplicate `[%@mel.import_attributes]'";
                  import_attributes :=
                    Some (loc, parse_import_attributes ~loc payload);
                  (st, mk_obj)
              | "mel.module" -> (
                  match Ast_payload.assert_strings ~loc payload with
                  | [ bundle ] ->
                      ( assign_module_binding ~loc st
                          (Import_from
                             {
                               bundle;
                               module_bind_name = Phint_nothing;
                               import_attributes = [];
                             }),
                        mk_obj )
                  | [ bundle; bind_name ] ->
                      ( assign_module_binding ~loc st
                          (Import_from
                             {
                               bundle;
                               module_bind_name = Phint_name bind_name;
                               import_attributes = [];
                             }),
                        mk_obj )
                  | [] ->
                      ( assign_module_binding ~loc st
                          (Module_as_value
                             {
                               bundle = Lazy.force prim_name_or_pval_prim;
                               module_bind_name = Phint_nothing;
                               import_attributes = [];
                             }),
                        mk_obj )
                  | _ ->
                      Location.raise_errorf ~loc
                        "`[%@mel.module ..]' expects, at most, a tuple of two \
                         strings (module name, variable name)")
              | "mel.scope" -> (
                  match Ast_payload.assert_strings ~loc payload with
                  | [] ->
                      Location.raise_errorf ~loc
                        "`[%@mel.scope ..]' expects a tuple of strings in its \
                         payload"
                  | scope :: scopes ->
                      ( { st with scopes = String_literals (scope :: scopes) },
                        mk_obj ))
              | "mel.variadic" -> ({ st with variadic = true }, mk_obj)
              | "mel.send" ->
                  check_name ~loc txt payload;
                  (assign_operation ~loc st Send, mk_obj)
              | "mel.send.pipe" ->
                  Location.raise_errorf ~loc
                    "`%s' has been removed. Use `@mel.send' with the \
                     `@mel.this` marker instead."
                    txt
              | "mel.set" ->
                  check_name ~loc txt payload;
                  (assign_operation ~loc st Set, mk_obj)
              | "mel.get" ->
                  check_name ~loc txt payload;
                  (assign_operation ~loc st Get, mk_obj)
              | "mel.new" ->
                  check_name ~loc txt payload;
                  (assign_operation ~loc st New, mk_obj)
              | "mel.set_index" ->
                  if String.length prim_name_check <> 0 then
                    Location.raise_errorf ~loc
                      "`%@mel.set_index' requires its `external' payload to be \
                       the empty string";
                  (assign_operation ~loc st Set_index, mk_obj)
              | "mel.get_index" ->
                  if String.length prim_name_check <> 0 then
                    Location.raise_errorf ~loc
                      "`%@mel.get_index' requires its `external' payload to be \
                       the empty string";
                  (assign_operation ~loc st Get_index, mk_obj)
              | "mel.obj" -> (st, true)
              | "mel.return" -> (
                  match Ast_payload.ident_or_record_as_config payload with
                  | Ok [ ({ txt; _ }, None) ] ->
                      ( { st with return_wrapper = return_wrapper ~loc txt },
                        mk_obj )
                  | Ok _ -> Error.err ~loc Not_supported_directive_in_mel_return
                  | Error s -> Location.raise_errorf ~loc "%s" s)
              | _ -> raise_notrace Not_handled_external_attribute
            in
            (attrs, st, mk_obj)
          with Not_handled_external_attribute -> (attr :: attrs, st, mk_obj))
        ~init:([], External_attributes.init, false)
        prim_attributes
    in
    let st =
      match !import_attributes with
      | None -> st
      | Some (loc, import_attributes) ->
          let module_binding =
            match st.module_binding with
            | Some (Import_from module_) ->
                External_attributes.Import_from
                  { module_ with import_attributes }
            | Some (Module_as_value module_) ->
                Module_as_value { module_ with import_attributes }
            | None ->
                Location.raise_errorf ~loc
                  "`[%@mel.import_attributes]' requires `[%@mel.module]'"
          in
          { st with module_binding = Some module_binding }
    in
    ( attrs,
      match mk_obj with
      | false -> External_attributes.External st
      | true -> (
          match st with
          | {
           operation = Value;
           module_binding = None;
           variadic = false;
           return_wrapper = Return_unset;
           scopes = No_mel_scope;
          } ->
              External_attributes.Obj
          | _ ->
              Location.raise_errorf ~loc
                "Found an attribute that conflicts with `[%@mel.obj]'") )

let is_user_option ty =
  match ty.ptyp_desc with
  | Ptyp_constr
      ({ txt = Lident "option" | Ldot (Lident "*predef*", "option"); _ }, [ _ ])
    ->
      true
  | _ -> false

type response = {
  pval_type : core_type;
  pval_prim : string list;
  pval_attributes : attributes;
  dont_inline_cross_module : bool;
}

type param_type = {
  label : Asttypes.arg_label;
  ty : core_type;
  attrs : attributes;
  loc : location;
}

let mk_fn_type (new_arg_types_ty : param_type list) (result : core_type) :
    core_type =
  List.fold_right
    ~f:(fun { label; ty; attrs; loc } acc ->
      {
        ptyp_desc = Ptyp_arrow (label, ty, acc);
        ptyp_loc = loc;
        ptyp_loc_stack = [];
        ptyp_attributes = attrs;
      })
    new_arg_types_ty ~init:result

let process_obj (loc : Location.t) (prim_name : string)
    (arg_types_ty : param_type list) (result_type : core_type) :
    core_type * External_ffi_types.t =
  if String.length prim_name > 0 then
    Location.raise_errorf ~loc
      "`[%@mel.obj]' requires its `external' payload to be the empty string"
  else
    let arg_kinds, new_arg_types_ty, (result_types : object_field list) =
      List.fold_right
        ~f:(fun
            param_type
            (arg_labels, (arg_types : param_type list), result_types)
          ->
          let new_arg_label, new_arg_types, output_tys =
            let arg_label =
              match (param_type.label, param_type.ty.ptyp_desc) with
              | Nolabel, _ | _, Ptyp_any -> param_type.label
              | _, _ -> (
                  match
                    Ast_attributes.iter_process_mel_string_as
                      param_type.ty.ptyp_attributes
                  with
                  | Some name -> (
                      match param_type.label with
                      | Labelled _ -> Labelled name
                      | Optional _ -> Optional name
                      | Nolabel -> param_type.label)
                  | None -> param_type.label)
            in
            let ty = param_type.ty in
            let param_loc = param_type.loc in
            let name_loc =
              let source_name, prefix_length =
                match param_type.label with
                | Labelled name -> (name, 0)
                | Optional name -> (name, 1)
                | Nolabel -> ("", 0)
              in
              let loc_start =
                {
                  param_loc.loc_start with
                  pos_cnum = param_loc.loc_start.pos_cnum + prefix_length;
                }
              in
              {
                param_loc with
                loc_start;
                loc_end =
                  {
                    loc_start with
                    pos_cnum = loc_start.pos_cnum + String.length source_name;
                  };
              }
            in
            let object_field name ty =
              Ast_helper.Of.tag ~loc:name_loc
                { Asttypes.txt = name; loc = name_loc }
                (Ast_location.mapper#core_type ty)
            in
            match arg_label with
            | Nolabel -> (
                match ty.ptyp_desc with
                | Ptyp_constr ({ txt = Lident "unit"; _ }, []) ->
                    ( External_arg_spec.empty_kind Extern_unit,
                      param_type :: arg_types,
                      result_types )
                | _ ->
                    Location.raise_errorf ~loc:ty.ptyp_loc
                      "`[%@mel.obj]' external declaration arguments must be \
                       one of:\n\
                       - a labelled argument\n\
                       - an optionally labelled argument\n\
                       - `unit' as the final argument")
            | Labelled name -> (
                let obj_arg_type = refine_obj_arg_type ~nolabel:false ty in
                match obj_arg_type with
                | Ignore ->
                    ( External_arg_spec.empty_kind obj_arg_type,
                      param_type :: arg_types,
                      result_types )
                | Arg_cst _ ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    ( {
                        arg_label = External_arg_spec.Obj_label.obj s;
                        arg_type = obj_arg_type;
                      },
                      arg_types,
                      (* ignored in [arg_types], reserved in [result_types] *)
                      result_types )
                | Nothing | Unwrap _ ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    ( {
                        arg_label = External_arg_spec.Obj_label.obj s;
                        arg_type = obj_arg_type;
                      },
                      param_type :: arg_types,
                      object_field name ty :: result_types )
                | Int _ ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    ( {
                        arg_label = External_arg_spec.Obj_label.obj s;
                        arg_type = obj_arg_type;
                      },
                      param_type :: arg_types,
                      object_field name
                        (let loc = ty.ptyp_loc in
                         [%type: int])
                      :: result_types )
                | Poly_var { spread = false; _ } ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    ( {
                        arg_label = External_arg_spec.Obj_label.obj s;
                        arg_type = obj_arg_type;
                      },
                      param_type :: arg_types,
                      object_field name
                        (let loc = ty.ptyp_loc in
                         [%type: string])
                      :: result_types )
                | Fn_uncurry_arity _ ->
                    Location.raise_errorf ~loc:ty.ptyp_loc
                      "`[%@mel.uncurry]' can't be used within `[@mel.obj]'"
                | Extern_unit -> assert false
                | Poly_var _ ->
                    raise
                      (Location.raise_errorf ~loc:param_loc
                         "`[%@mel.obj]' must not be used with labelled \
                          polymorphic variants carrying payloads"
                         name))
            | Optional name -> (
                let obj_arg_type = get_opt_arg_type ty in
                match obj_arg_type with
                | Ignore ->
                    ( External_arg_spec.empty_kind obj_arg_type,
                      param_type :: arg_types,
                      result_types )
                | Nothing | Unwrap _ ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    (* XXX(anmonteiro): it's unsafe to just read the type
                             of the labelled argument declaration, since it
                             could be `'a` in the implementation, and e.g.
                             `bool` in the interface. See
                             https://github.com/melange-re/melange/pull/58 for
                             a test case. *)
                    ( {
                        arg_label =
                          External_arg_spec.Obj_label.optional
                            ~for_sure_no_nested_option:false s;
                        arg_type = obj_arg_type;
                      },
                      param_type :: arg_types,
                      object_field name
                        (Ast_helper.Typ.constr ~loc:ty.ptyp_loc
                           {
                             txt = Ast_literal.js_undefined;
                             loc = Location.none;
                           }
                           [ ty ])
                      :: result_types )
                | Int _ ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    ( {
                        arg_label =
                          External_arg_spec.Obj_label.optional
                            ~for_sure_no_nested_option:true s;
                        arg_type = obj_arg_type;
                      },
                      param_type :: arg_types,
                      object_field name
                        (Ast_helper.Typ.constr ~loc:ty.ptyp_loc
                           {
                             txt = Ast_literal.js_undefined;
                             loc = Location.none;
                           }
                           [
                             (let loc = ty.ptyp_loc in
                              [%type: int]);
                           ])
                      :: result_types )
                | Poly_var { spread = false; _ } ->
                    let s = Melange_ffi.Lam_methname.translate name in
                    ( {
                        arg_label =
                          External_arg_spec.Obj_label.optional
                            ~for_sure_no_nested_option:true s;
                        arg_type = obj_arg_type;
                      },
                      param_type :: arg_types,
                      object_field name
                        (Ast_helper.Typ.constr ~loc:ty.ptyp_loc
                           {
                             txt = Ast_literal.js_undefined;
                             loc = Location.none;
                           }
                           [
                             (let loc = ty.ptyp_loc in
                              [%type: string]);
                           ])
                      :: result_types )
                | Arg_cst _ ->
                    Location.raise_errorf ~loc:param_loc
                      "`[%@mel.as ..]' is not supported within optionally \
                       labelled arguments yet"
                | Fn_uncurry_arity _ ->
                    Location.raise_errorf ~loc:param_loc
                      "`[%@mel.uncurry]' can't be used within `[@mel.obj]'"
                | Extern_unit -> assert false
                | Poly_var _ ->
                    Location.raise_errorf ~loc:param_loc
                      "`[%@mel.obj]' must not be used with optionally labelled \
                       polymorphic variants carrying payloads"
                      name)
          in
          (new_arg_label :: arg_labels, new_arg_types, output_tys))
        arg_types_ty ~init:([], [], [])
    in
    let result =
      let open Ast_helper in
      match result_type.ptyp_desc with
      (* TODO: do we need do some error checking here *)
      (* result type cannot be labeled *)
      | Ptyp_any ->
          let loc = Ast_location.ghost loc in
          Ast_core_type.to_js_type ~loc (Typ.object_ ~loc result_types Closed)
      | _ -> result_type
    in
    let new_arg_types_ty =
      List.map new_arg_types_ty ~f:(fun param_type ->
          { param_type with loc = Ast_location.ghost param_type.loc })
    in
    ( mk_fn_type new_arg_types_ty result,
      External_ffi_types.ffi_obj_create arg_kinds )

let mel_send_this_index arg_type_specs arg_types =
  let find_index ~f:p =
    let rec aux i = function
      | [] -> None
      | a :: l -> if p a then Some i else aux (i + 1) l
    in
    aux 0
  in
  let mel_this_idx =
    find_index
      ~f:(fun { attrs; _ } ->
        List.exists
          ~f:(fun ({ attr_name = { txt; _ }; _ } as attr) ->
            match txt with
            | "mel.this" ->
                Mel_ast_invariant.mark_used_mel_attribute attr;
                true
            | _ -> false)
          attrs)
      arg_types
  in
  match mel_this_idx with
  | Some self_idx -> self_idx
  | None ->
      (* find the first non-constant argument *)
      find_index
        ~f:(function
          | { External_arg_spec.Param.arg_type = Arg_cst _; _ } -> false
          | _ -> true)
        arg_type_specs
      |> Option.get

module External_desc = struct
  type target =
    | Named of {
        external_module_name : External_ffi_types.External_module_name.t option;
        scopes : string list;
      }
    | Module_as_value of External_ffi_types.External_module_name.t

  type call = { target : target; variadic : bool }
  type send = { scopes : string list; variadic : bool }

  type operation =
    | Value of call
    | New of call
    | Send of send
    | Send_new of send
    | Get of string list
    | Set of string list
    | Get_index of string list
    | Set_index of string list

  type t = {
    operation : operation;
    return_wrapper : External_ffi_types.return_wrapper;
  }

  let named_call ~scopes ~variadic external_module_name =
    { target = Named { external_module_name; scopes }; variadic }

  let of_attributes ~loc (st : External_attributes.desc) : t =
    let scopes =
      match st.scopes with
      | No_mel_scope -> []
      | String_literals scopes -> Nonempty_list.to_list scopes
    in
    let operation =
      match st with
      | { operation = Set_index; module_binding = None; variadic = false; _ } ->
          Set_index scopes
      | { operation = Set_index; _ } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "Found an attribute that conflicts with `[@mel.set_index]'")
      | { operation = Get_index; module_binding = None; variadic = false; _ } ->
          Get_index scopes
      | { operation = Get_index; _ } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "Found an attribute that conflicts with `@mel.get_index'")
      | {
       operation = Value;
       module_binding = Some (Module_as_value external_module_name);
       scopes = No_mel_scope;
       variadic;
       _;
      } ->
          Value { target = Module_as_value external_module_name; variadic }
      | {
       operation = New;
       module_binding = Some (Module_as_value external_module_name);
       scopes = No_mel_scope;
       variadic;
       _;
      } ->
          New { target = Module_as_value external_module_name; variadic }
      | {
       operation = Send | Send_new;
       module_binding = Some (Module_as_value _);
       _;
      } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "`@mel.send' doesn't import from a module. `@mel.module' is not \
                necessary here.")
      | { operation = Value; module_binding = None; variadic; _ } ->
          Value (named_call ~scopes ~variadic None)
      | {
       operation = Value;
       module_binding = Some (Import_from module_name);
       variadic;
       _;
      } ->
          Value (named_call ~scopes ~variadic (Some module_name))
      | { operation = Send; module_binding = None; variadic; _ } ->
          Send { scopes; variadic }
      | { operation = Send_new; module_binding = None; variadic; _ } ->
          Send_new { scopes; variadic }
      | { operation = Send | Send_new; _ } ->
          Location.raise_errorf ~loc
            "Found an attribute that can't be used with `[%@mel.send]'"
      | { operation = New; module_binding = None; variadic; _ } ->
          New (named_call ~scopes ~variadic None)
      | {
       operation = New;
       module_binding = Some (Import_from module_name);
       variadic;
       _;
      } ->
          New (named_call ~scopes ~variadic (Some module_name))
      | {
       operation = New;
       module_binding = Some (Module_as_value _);
       scopes = String_literals _;
       _;
      } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "Found an attribute that can't be used with `@mel.new'")
      | { operation = Set; module_binding = None; variadic = false; _ } ->
          Set scopes
      | { operation = Set; _ } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "Found an attribute that can't be used with `[@mel.set]'")
      | { operation = Get; module_binding = None; variadic = false; _ } ->
          Get scopes
      | { operation = Get; _ } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "Found an attribute that can't be used with `[@mel.get]'")
      | {
       operation = Value;
       module_binding = Some (Module_as_value _);
       scopes = String_literals _;
       _;
      } ->
          Error.err ~loc
            (Conflict_ffi_attribute
               "`@mel.scope' can't be used when `@mel.module' has no payload")
    in
    { operation; return_wrapper = st.return_wrapper }
end

let external_spec_of_desc ~loc (st : External_desc.t)
    (prim_name_or_pval_prim : string Lazy.t) arg_type_specs_length arg_types_ty
    (arg_type_specs :
      External_arg_spec.Arg_label.t External_arg_spec.Param.t list) :
    External_ffi_types.External_spec.t =
  let send ~scopes ~variadic ~new_ : External_ffi_types.External_spec.t =
    (* PR #2162 - since when we assemble arguments the first argument in
       [@@send] is ignored *)
    match arg_type_specs with
    | [] ->
        Location.raise_errorf ~loc
          "`[%@mel.send]` requires a function with at least one argument"
    | [ { arg_type = Arg_cst _; arg_label = _ } ] ->
        Location.raise_errorf ~loc
          "`[%@mel.send]`'s must have at least a non-constant argument"
    | _ :: _ ->
        Js_send
          {
            variadic;
            name = Lazy.force prim_name_or_pval_prim;
            scopes;
            self_idx = mel_send_this_index arg_type_specs arg_types_ty;
            new_;
          }
  in
  let reject_erased_unit attr =
    if
      List.exists arg_type_specs
        ~f:(fun { External_arg_spec.Param.arg_type; _ } ->
          match arg_type with Extern_unit -> true | _ -> false)
    then
      Location.raise_errorf ~loc
        "`[%@mel.%s]' does not support erased unit arguments" attr
  in
  match st.operation with
  | Set_index scopes -> (
      match arg_type_specs_length with
      | 3 ->
          reject_erased_unit "set_index";
          Js_set_index { scopes }
      | _ ->
          Location.raise_errorf ~loc
            "`[%@mel.set_index]' requires a function of 3 arguments: `'t -> \
             'key -> 'value -> unit'")
  | Get_index scopes -> (
      match arg_type_specs_length with
      | 2 ->
          reject_erased_unit "get_index";
          Js_get_index { scopes }
      | _ ->
          Location.raise_errorf ~loc
            "`[%@mel.get_index]' requires a function of 2 arguments: `'t -> \
             'key -> 'value'")
  | Value { target = Module_as_value external_module_name; variadic } -> (
      match arg_types_ty with
      | [] -> Js_module_as_var external_module_name
      | _ -> Js_module_as_fn { variadic; external_module_name })
  | New { target = Module_as_value external_module_name; variadic = _ } ->
      Js_module_as_class external_module_name
  | Value { target = Named { external_module_name; scopes }; variadic } -> (
      let name = Lazy.force prim_name_or_pval_prim in
      match arg_type_specs_length with
      | 0 ->
          (* FIXME: variadic is not supported here. *)
          Js_var { name; external_module_name; scopes }
      | _ -> Js_call { variadic; name; external_module_name; scopes })
  | Send { scopes; variadic } -> send ~scopes ~variadic ~new_:false
  | Send_new { scopes; variadic } -> send ~scopes ~variadic ~new_:true
  | New { target = Named { external_module_name; scopes }; variadic } ->
      Js_new
        {
          name = Lazy.force prim_name_or_pval_prim;
          external_module_name;
          variadic;
          scopes;
        }
  | Set scopes -> (
      match arg_type_specs_length with
      | 2 ->
          reject_erased_unit "set";
          Js_set { name = Lazy.force prim_name_or_pval_prim; scopes }
      | _ ->
          Location.raise_errorf ~loc
            "`[%@mel.set]' requires a function of two arguments")
  | Get scopes -> (
      (match arg_type_specs with
      | [ { arg_type = Extern_unit; _ } ] ->
          Location.raise_errorf ~loc
            "`[%@mel.get]' requires an object argument, not an erased unit \
             argument"
      | _ -> ());
      match arg_type_specs_length with
      | 1 -> Js_get { name = Lazy.force prim_name_or_pval_prim; scopes }
      | _ ->
          Location.raise_errorf ~loc
            "`[%@mel.get]' requires a function of only one argument")

module From_attributes = struct
  type t = {
    pval_type : core_type;
    pval_attributes : attributes;
    ffi : External_ffi_types.t;
    dont_inline_cross_module : bool;
  }

  let check_ffi =
    let valid_js_char =
      let a =
        Array.init 256 ~f:(fun i ->
            let c = Char.chr i in
            (c >= 'a' && c <= 'z')
            || (c >= 'A' && c <= 'Z')
            || (c >= '0' && c <= '9')
            || c = '_' || c = '$')
      in
      fun c -> Array.unsafe_get a (Char.code c)
    in
    let valid_first_js_char =
      let a =
        Array.init 256 ~f:(fun i ->
            let c = Char.chr i in
            (c >= 'a' && c <= 'z')
            || (c >= 'A' && c <= 'Z')
            || c = '_' || c = '$')
      in
      fun c -> Array.unsafe_get a (Char.code c)
    in
    (* Approximation could be improved *)
    let valid_ident (s : string) =
      let len = String.length s in
      len > 0
      && valid_js_char s.[0]
      && valid_first_js_char s.[0]
      &&
      let module E = struct
        exception E
      end in
      try
        for i = 1 to len - 1 do
          if not (valid_js_char (String.unsafe_get s i)) then raise E.E
        done;
        true
      with E.E -> false
    in
    let check_external_module_name ~loc x =
      match x with
      | { External_ffi_types.External_module_name.bundle = ""; _ }
      | { module_bind_name = Phint_name ""; _ } ->
          Location.raise_errorf ~loc "`@mel.module' name cannot be empty"
      | _ -> ()
    in
    let valid_global_name ~loc txt =
      if not (valid_ident txt) then
        let v = String.split_by txt ~keep_empty:true ~f:(Char.equal '.') in
        List.iter
          ~f:(fun s ->
            if not (valid_ident s) then
              Location.raise_errorf ~loc
                "%S isn't a valid JavaScript identifier" txt)
          v
    in
    fun ~loc ffi : bool ->
      let xrelative = ref false in
      let upgrade bool = if not !xrelative then xrelative := bool in
      (match ffi with
      | External_ffi_types.External_spec.Js_var
          { name; external_module_name; _ } ->
          upgrade (Paths.is_relative_module_specifier name);
          Option.iter
            ~f:(fun (name : External_ffi_types.External_module_name.t) ->
              upgrade (Paths.is_relative_module_specifier name.bundle))
            external_module_name;
          valid_global_name ~loc name
      | Js_send _ | Js_set _ | Js_get _ ->
          (* see https://github.com/rescript-lang/rescript-compiler/issues/2583 *)
          ()
      | Js_get_index _ (* TODO: check scopes *) | Js_set_index _ -> ()
      | Js_module_as_var external_module_name
      | Js_module_as_fn { external_module_name; variadic = _ }
      | Js_module_as_class external_module_name ->
          upgrade
            (Paths.is_relative_module_specifier external_module_name.bundle);
          check_external_module_name ~loc external_module_name
      | Js_new { external_module_name; name; _ }
      | Js_call { external_module_name; name; variadic = _; scopes = _ } ->
          Option.iter
            ~f:(fun
                (external_module_name :
                  External_ffi_types.External_module_name.t)
              ->
              upgrade
                (Paths.is_relative_module_specifier external_module_name.bundle))
            external_module_name;
          Option.iter
            ~f:(fun name -> check_external_module_name ~loc name)
            external_module_name;
          valid_global_name ~loc name);
      !xrelative

  let check_return_wrapper ~loc ~is_uncurried
      (wrapper : External_ffi_types.return_wrapper) result_type =
    match wrapper with
    | Return_identity -> wrapper
    | Return_unset -> (
        match (is_uncurried, result_type.ptyp_desc) with
        | false, Ptyp_constr ({ txt = Lident "unit"; _ }, []) ->
            Return_replaced_with_unit
        | _ -> wrapper)
    | Return_undefined_to_opt | Return_null_to_opt
    | Return_null_undefined_to_opt ->
        if is_user_option result_type then wrapper
        else Error.err ~loc Expect_opt_in_mel_return_to_opt
    | Return_replaced_with_unit ->
        assert false (* Not going to happen from user input*)

  (* Note that the passed [type_annotation] is already processed by visitor pattern before*)
  let parse =
    let list_of_arrow (ty : core_type) : core_type * param_type list =
      let rec aux (ty : core_type) acc =
        match ty.ptyp_desc with
        | Ptyp_arrow (label, t1, t2) ->
            aux t2
              (({
                  label;
                  ty = t1;
                  attrs = ty.ptyp_attributes @ t1.ptyp_attributes;
                  loc = ty.ptyp_loc;
                }
                 : param_type)
              :: acc)
        | Ptyp_poly (_, ty) ->
            (* should not happen? *)
            Error.err ~loc:ty.ptyp_loc Unhandled_poly_type
        | _ -> (ty, List.rev acc)
      in
      aux ty []
    in
    let has_mel_uncurry (attrs : attribute list) =
      List.exists
        ~f:(fun { attr_name = { txt; loc = _ }; _ } ->
          match txt with "mel.uncurry" -> true | _ -> false)
        attrs
    in
    fun ~loc
      ~is_uncurried
      (type_annotation : core_type)
      (prim_attributes : attribute list)
      ~pval_name
      ~prim_name
    ->
      (* sanity check here
      {[ int -> int -> (int -> int -> int [@uncurry])]}
      It does not make sense *)
      if has_mel_uncurry type_annotation.ptyp_attributes then
        Location.raise_errorf ~loc
          "`[%@mel.uncurry]' must not be applied to the entire annotation"
      else
        let prim_name_or_pval_name =
          (* TODO(anmonteiro): need check name *)
          match String.length prim_name with
          | 0 ->
              lazy
                (Mel_ast_invariant.warn ~loc (Fragile_external pval_name);
                 pval_name)
          | _ -> lazy prim_name
        in
        let result_type, arg_types_ty =
          (* Note this assumes external type is syntactic (no abstraction)*)
          list_of_arrow type_annotation
        in
        if has_mel_uncurry result_type.ptyp_attributes then
          Location.raise_errorf ~loc
            "`[%@mel.uncurry]' cannot be applied to the return type"
        else
          let unused_attrs, attributes =
            parse_external_attributes ~loc prim_name prim_name_or_pval_name
              prim_attributes
          in
          match attributes with
          | Obj ->
              (* warn unused attributes here ? *)
              let new_type, spec =
                process_obj loc prim_name arg_types_ty result_type
              in
              {
                pval_type = new_type;
                ffi = spec;
                pval_attributes = unused_attrs;
                dont_inline_cross_module = false;
              }
          | External external_attributes ->
              let has_mel_send =
                External_attributes.is_send external_attributes.operation
              in
              let arg_type_specs, new_arg_types_ty, (arg_type_specs_length, _) =
                let (init
                      : External_arg_spec.Arg_label.t External_arg_spec.Param.t
                        list
                        * param_type list
                        * (int * bool)) =
                  ([], [], (0, false))
                in
                List.fold_right
                  ~f:(fun
                      param_type
                      (arg_type_specs, arg_types, (i, last_was_mel_this))
                    ->
                    let arg_label = param_type.label in
                    let ty = param_type.ty in
                    let is_variadic =
                      (i = 0 || (i = 1 && last_was_mel_this))
                      && external_attributes.variadic
                    in
                    let is_mel_this_and_send =
                      has_mel_send
                      && List.exists
                           ~f:(fun { attr_name = { txt; _ }; _ } ->
                             txt = "mel.this")
                           param_type.attrs
                    in
                    (if is_variadic && not is_mel_this_and_send then
                       match arg_label with
                       | Optional _ ->
                           Location.raise_errorf ~loc:ty.ptyp_loc
                             "`[%@mel.variadic]' cannot be applied to an \
                              optionally labelled argument"
                       | Labelled _ | Nolabel -> (
                           match ty.ptyp_desc with
                           | Ptyp_any ->
                               Location.raise_errorf ~loc:ty.ptyp_loc
                                 "`[%@mel.variadic]' expects its last argument \
                                  to be an array"
                           | _ -> (
                               match spec_of_ptyp ~nolabel:true ty with
                               | Nothing -> (
                                   match ty.ptyp_desc with
                                   | Ptyp_constr
                                       ({ txt = Lident "array"; _ }, [ _ ]) ->
                                       ()
                                   | _ ->
                                       Location.raise_errorf ~loc:ty.ptyp_loc
                                         "`[%@mel.variadic]' expects its last \
                                          argument to be an array")
                               | _ ->
                                   Location.raise_errorf ~loc:ty.ptyp_loc
                                     "`[%@mel.variadic]' expects its last \
                                      argument to be an array")));
                    let ( (arg_label : External_arg_spec.Arg_label.t),
                          arg_type,
                          new_arg_types ) =
                      match arg_label with
                      | Optional _ -> (
                          match get_opt_arg_type ty with
                          | Poly_var { spread = true; _ } ->
                              (* ?x:([`x of int ] [@string]) does not make sense *)
                              Location.raise_errorf ~loc:param_type.ty.ptyp_loc
                                "`[%@mel.as ..]' must not be used with an \
                                 optionally labelled polymorphic variant"
                          | arg_type ->
                              (Arg_optional, arg_type, param_type :: arg_types))
                      | Labelled _ -> (
                          let arg_type =
                            refine_arg_type ~nolabel:false ~has_mel_send ty
                          in
                          ( Arg_label,
                            arg_type,
                            match arg_type with
                            | Arg_cst _ -> arg_types
                            | _ -> param_type :: arg_types ))
                      | Nolabel -> (
                          let arg_type =
                            refine_arg_type ~nolabel:true ~has_mel_send ty
                          in
                          ( Arg_empty,
                            arg_type,
                            match arg_type with
                            | Arg_cst _ -> arg_types
                            | _ -> param_type :: arg_types ))
                    in
                    ( { External_arg_spec.Param.arg_label; arg_type }
                      :: arg_type_specs,
                      new_arg_types,
                      match arg_type with
                      | Ignore -> (i, last_was_mel_this)
                      | _ -> (i + 1, is_mel_this_and_send) ))
                  arg_types_ty ~init
              in
              (* Keep modifier validation after argument validation so competing
                 diagnostics retain their existing precedence. *)
              let external_desc =
                External_desc.of_attributes ~loc external_attributes
              in
              let ffi =
                external_spec_of_desc ~loc external_desc prim_name_or_pval_name
                  arg_type_specs_length arg_types_ty arg_type_specs
              in
              let relative = check_ffi ~loc ffi in
              (* result type can not be labeled *)
              (* currently we don't process attributes of return type, in the
                 future we may *)
              let return_wrapper =
                check_return_wrapper ~loc ~is_uncurried
                  external_desc.return_wrapper result_type
              in
              {
                pval_type = mk_fn_type new_arg_types_ty result_type;
                ffi =
                  External_ffi_types.ffi_mel arg_type_specs return_wrapper ffi;
                pval_attributes = unused_attrs;
                dont_inline_cross_module = relative;
              }
end

let handle_attributes_as_string ~loc (typ : core_type) (attrs : attribute list)
    (pval_name : string) (prim_name : string) =
  let wrapper_loc = typ.ptyp_loc in
  let typ, loc, wrapper =
    match typ.ptyp_desc with
    | Ptyp_constr
        ({ txt = Ldot (Ldot (Lident "Js", "Fn"), arity); loc }, [ fn_type ]) ->
        ( fn_type,
          loc,
          Some
            (fun x ->
              let arity_loc = Ast_location.ghost loc in
              Ast_helper.Typ.constr ~loc:wrapper_loc
                { txt = Ldot (Ast_literal.js_fn, arity); loc = arity_loc }
                [ x ]) )
    | _ -> (typ, loc, None)
  in
  let {
    From_attributes.pval_type;
    ffi;
    pval_attributes;
    dont_inline_cross_module;
  } =
    let is_uncurried = Option.is_some wrapper in
    From_attributes.parse ~loc ~is_uncurried typ attrs ~pval_name ~prim_name
  in
  {
    pval_type =
      (match wrapper with
      | Some wrapper_fn -> wrapper_fn pval_type
      | None -> pval_type);
    pval_prim = [ prim_name; prim_name ];
    pval_attributes = Ast_attributes.mel_ffi ffi :: pval_attributes;
    dont_inline_cross_module;
  }

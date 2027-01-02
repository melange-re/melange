(* Copyright (C) 2015-2016 Bloomberg Finance L.P.
 * Copyright (C) 2017- Hongbo Zhang, Authors of ReScript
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

type constant_origin = Expr | Pattern

let check_constant ~loc ~kind (const : Parsetree.constant) =
  match
#if OCAML_VERSION >= (5, 3, 0)
    const.pconst_desc
#else
    const
#endif
  with
  | Pconst_string (_, _, Some s) -> (
    if Melange_ffi.Utf8_string.is_unescaped s then (
      match kind with
      | Expr -> Location.prerr_warning loc (Mel_uninterpreted_delimiters s)
      | Pattern ->
        Location.raise_errorf ~loc
          "Unicode strings cannot currently be used in pattern matching"))
  | Pconst_integer (s, None) -> (
    (* range check using int32
       It is better to give a warning instead of error to avoid make people unhappy.
       It also has restrictions in which platform bsc is running on since it will
       affect int ranges *)
    try ignore (Int32.of_string s)
    with _ -> Location.prerr_warning loc Mel_integer_literal_overflow)
  | Pconst_integer (_, Some 'n') ->
    Location.raise_errorf ~loc
      "`nativeint' is not currently supported in Melange. The `n' suffix \
       cannot be used."
  | _ -> ()

module Core_type = struct
  let rec get_uncurry_arity_aux (ty : Parsetree.core_type) acc =
    match ty.ptyp_desc with
    | Ptyp_arrow (_, _, new_ty) -> get_uncurry_arity_aux new_ty (succ acc)
    | Ptyp_poly (_, ty) -> get_uncurry_arity_aux ty acc
    | _ -> acc

  let get_curry_arity ty = get_uncurry_arity_aux ty 0
  let is_arity_one ty = get_curry_arity ty = 1
end

let emit_external_warnings_on_structure, emit_external_warnings_on_signature =
  let emit_external_warnings =
    let has_mel_attributes attrs =
      Melange_ffi.External_ffi_attributes.has_mel_attributes
        (List.map ~f:(fun (attr: Parsetree.attribute) -> attr.attr_name.txt) attrs)
    in
    let print_unprocessed_alert ~loc =
      Location.prerr_alert loc
        {
          Warnings.kind = "unprocessed";
          message =
            "`[@mel.*]' attributes found in external declaration. Did you forget \
             to preprocess with `melange.ppx'?";
          def = Location.none;
          use = loc;
        }
    in
    let print_unprocessed_uncurried_alert ~loc =
      Location.prerr_alert loc
        {
          Warnings.kind = "unprocessed";
          message =
            "Found uncurried (`[@u]') attribute. Did you forget to preprocess \
             with `melange.ppx'?";
          def = Location.none;
          use = loc;
        }
    in

    let super = Ast_iterator.default_iterator in
    {
      super with
      signature_item = (fun self sigi ->
          match sigi.psig_desc with
          | Psig_value { pval_attributes; pval_loc; _ } ->
              (match has_mel_attributes pval_attributes with
              | true -> print_unprocessed_alert ~loc:pval_loc
              | false -> super.signature_item self sigi)
          | _ -> super.signature_item self sigi);
      expr = (fun self a ->
          (match
             List.find
               ~f:(fun { Parsetree.attr_name = { txt; _ }; _ } -> txt = "u")
               a.pexp_attributes
           with
          | { attr_name = { loc; _ }; _ } ->
              print_unprocessed_uncurried_alert ~loc
          | exception Not_found -> ());

          match a.pexp_desc with
          | Pexp_constant const -> check_constant ~loc:a.pexp_loc ~kind:Expr const
          | Pexp_apply ({ pexp_desc = Pexp_ident { txt = Lident op; loc }; _ }, _)
            -> (
              match Melange_ffi.External_ffi_types.Operator.of_string op with
              | Some op
                when Melange_ffi.External_ffi_types.Operator.is_infix op ->
                  print_unprocessed_alert ~loc
              | Some _ | None -> ())
          | _ -> super.expr self a);
      value_description = (fun self v ->
#if OCAML_VERSION < (5,6,0)
          match v with
          | ({ pval_loc; pval_prim = "%identity" :: _; pval_type; _ } :
              Parsetree.value_description)
            when not (Core_type.is_arity_one pval_type) ->
              Location.raise_errorf ~loc:pval_loc
                "The `%%identity' primitive type must take a single argument ('a \
                 -> 'b)"
          | { pval_attributes; pval_loc; _ } ->
              (match has_mel_attributes pval_attributes with
              | true -> print_unprocessed_alert ~loc:pval_loc
              | false -> super.value_description self v));
#else
          let { Parsetree.pval_attributes; pval_loc; _ } = v in
          match has_mel_attributes pval_attributes with
          | true -> print_unprocessed_alert ~loc:pval_loc
          | false -> super.value_description self v);
      primitive_description = (fun self p ->
          match p with
          | ({ pprim_loc; pprim_kind = Pprim_decl (pprim_type, "%identity" :: _); _ } :
              Parsetree.primitive_description)
            when not (Core_type.is_arity_one pprim_type) ->
              Location.raise_errorf ~loc:pprim_loc
                "The `%%identity' primitive type must take a single argument ('a \
                 -> 'b)"
          | { pprim_attributes; pprim_loc; _ } ->
              (match has_mel_attributes pprim_attributes with
              | true -> print_unprocessed_alert ~loc:pprim_loc
              | false -> super.primitive_description self p));
#endif
      pat = (fun self (pat : Parsetree.pattern) ->
          match pat.ppat_desc with
          | Ppat_constant constant ->
              check_constant ~loc:pat.ppat_loc ~kind:Pattern constant
          | Ppat_record ([], _) ->
              Location.raise_errorf ~loc:pat.ppat_loc
                "Empty record pattern is not supported"
          | _ -> super.pat self pat);
    }
  in
  emit_external_warnings.structure emit_external_warnings,
  emit_external_warnings.signature emit_external_warnings

let external_ffi attrs =
  let read ffi (attr : Parsetree.attribute) =
    match attr.attr_name with
    | { txt = "mel.internal.ffi"; loc } -> (
        match ffi, attr.attr_payload with
        | Some _, _ ->
            Location.raise_errorf ~loc
              "Duplicate `[@mel.internal.ffi \"..\"]' annotation"
        | None, PStr [{ pstr_desc = Pstr_eval ({ pexp_desc = Pexp_constant c; _ }, _); _ }] -> (
            match
#if OCAML_VERSION >= (5, 3, 0)
              c.pconst_desc
#else
              c
#endif
            with
            | Pconst_string (s, _, _) -> Some s
            | _ -> None)
        | None, _ ->
            Location.raise_errorf ~loc
              "`[@mel.internal.ffi \"..\"]' annotation must be a string")
    | _ -> ffi
  in
  let ffi = List.fold_left attrs ~init:None ~f:read in
  Melange_ffi.External_ffi_types.from_string (Option.value ~default:"" ffi)

let check_record_tag tag fields =
  List.iter fields ~f:(fun (field : Types.label_declaration) ->
      let alias =
        List.find_map field.ld_attributes ~f:Record_attributes_check.find_name_with_loc
      in
      let label = Ident.name field.ld_id in
      let name = match alias with Some name -> name.txt | None -> label in
      if String.equal name tag then
        Location.raise_errorf ~loc:field.ld_loc
          "Inline record field %s conflicts with the JavaScript tag %S"
          label tag)

let check_payload_tag constructors (c : Types.constructor_declaration) =
  match c.cd_args with
  | Cstr_record fields ->
      let tag = Lam_variant_tag.process_tag_name c.cd_attributes in
      check_record_tag (Option.value tag ~default:Js_dump_lit.tag) fields
  | Cstr_tuple (_ :: _ as args) when c.cd_attributes <> [] ->
      Option.iter (Lam_variant_tag.process_tag_name c.cd_attributes) ~f:(fun tag ->
          let constr = Ident.name c.cd_id in
          (* Js_dump omits the tag on (::) when it is the only block. *)
          let other_block (other : Types.constructor_declaration) =
            other != c && other.cd_args <> Cstr_tuple []
          in
          if not (Js_op.is_cons constr) || List.exists constructors ~f:other_block then
            List.iteri args ~f:(fun i _ ->
                let key = Js_exp_make.variant_pos ~constr (Int32.of_int i) in
                if String.equal tag key then
                  Location.raise_errorf ~loc:c.cd_loc
                    "Argument %d of constructor %s conflicts with the JavaScript tag %S"
                    (i + 1) constr tag))
  | Cstr_tuple _ -> ()

let check_typed_structure, check_typed_signature =
  let check_inline ~env ~typ ~loc (constant : Melange_ffi.Lam_constant.t) =
    let path =
      match constant with
      | Const_int _ -> Predef.path_int
      | Const_int64 _ -> Predef.path_int64
      | Const_float _ -> Predef.path_float
      | Const_string _ -> Predef.path_string
      | Const_js_true | Const_js_false -> Predef.path_bool
      | _ -> assert false
    in
    let fits =
      match Types.get_desc (Ctype.expand_head_opt env typ) with
      | Tconstr ((Path.Pident id as declared), _, _) when Ident.is_predef id ->
          Path.same declared path
      | Tconstr (declared, _, _) -> (
          (* A signature can hide the representation of an abstract type. *)
          match Env.find_type declared env with
          | { type_kind =
#if OCAML_VERSION >= (5, 2, 0)
                Type_abstract _;
#else
                Type_abstract;
#endif
              type_manifest = None; _ } -> true
          | _ | (exception Not_found) -> false)
      | _ -> false
    in
    if not fits then
      Location.raise_errorf ~loc
        "This inline constant has type %s, but is declared with type %s"
        (Path.name path) (Format.asprintf "%a" Printtyp.type_expr typ)
  in
  let rec is_function env ty =
    match Types.get_desc (Ctype.expand_head env ty) with
    | Tarrow _ -> true
    | Tpoly (ty, _) -> is_function env ty
    | Tconstr (Path.Pdot (Path.Pdot (Path.Pident id, "Fn"), name), _, _)
      when Ident.same id (Ident.create_persistent "Js") ->
        String.starts_with ~prefix:"arity" name
    | _ -> false
  in
  let check ~env ~typ ~loc attrs =
    match external_ffi attrs with
    | Ffi_mel ((Params [] | Param_number 0), _, (Js_new _ | Js_module_as_class _))
      when is_function env typ ->
        Location.raise_errorf ~loc
          "`%s' requires explicit argument types for a function-valued external"
          "[@@mel.new]"
    | Ffi_inline_const constant -> check_inline ~env ~typ ~loc constant
    | _ -> ()
  in
  let super = Tast_iterator.default_iterator in
  let iterator =
    { super with
      type_declaration = (fun self decl ->
          (match decl.typ_type.type_kind with
          | Type_variant (constructors, Variant_regular) ->
              List.iter constructors ~f:(check_payload_tag constructors)
          | _ -> ());
          super.type_declaration self decl);
      extension_constructor = (fun self ext ->
          (match ext.ext_type.ext_args with
          | Cstr_record fields -> check_record_tag Js_dump_lit.exception_id fields
          | Cstr_tuple _ -> ());
          super.extension_constructor self ext);
#if OCAML_VERSION >= (5, 6, 0)
      primitive_description = (fun self p ->
          (match p.prim_kind with
           | Tprim_decl (ty, _) ->
             check ~env:ty.ctyp_env ~typ:p.prim_val.val_type
               ~loc:p.prim_loc p.prim_attributes
           | Tprim_alias _ -> ());
          super.primitive_description self p)
#else
      value_description = (fun self v ->
          check ~env:v.val_desc.ctyp_env ~typ:v.val_val.val_type
            ~loc:v.val_loc v.val_attributes;
          super.value_description self v)
#endif
    }
  in
  let check_structure structure =
    (* Inline constants become literals in Lambda. Remember the defining
       units while the paths and their environments are still available. *)
    let modules = ref Ident.Set.empty in
    let expr self (e : Typedtree.expression) =
      (match e.exp_desc with
       | Texp_ident ((Pdot _ as path), _,
           { val_kind = Val_prim { prim_arity = 0; prim_attrs; _ }; _ }) ->
           (match external_ffi prim_attrs with
            | Ffi_inline_const _ ->
                let path = Env.normalize_value_path (Some e.exp_loc) e.exp_env path in
                let id = Path.head path in
                if Ident.global id then modules := Ident.Set.add id !modules
            | _ -> ())
       | _ -> ());
      super.expr self e
    in
    (* Validate [module type of] expressions without adding runtime imports. *)
    let module_type _ mty = iterator.module_type iterator mty in
    let iterator = { iterator with expr; module_type } in
    iterator.structure iterator structure;
    !modules
  in
  check_structure, iterator.signature iterator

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
module E = Js_exp_make

(*
   [bind_name] is a hint to the compiler to generate
   better names for external module
*)
(* let handle_external
     ({bundle ; module_bind_name} : External_ffi_types.external_module_name)
   : Ident.t * string
   =
   Lam_compile_env.add_js_module module_bind_name bundle ,
   bundle *)

let external_var
    ({ bundle; module_bind_name } : External_ffi_types.External_module_name.t)
    ~dynamic_import =
  let id =
    Lam_compile_env.add_js_module module_bind_name bundle ~default:false
      ~dynamic_import
  in
  E.external_var id ~external_name:bundle ~dynamic_import

(* let handle_external_opt
     (module_name : External_ffi_types.external_module_name option)
   : (Ident.t * string) option =
   match module_name with
   | Some module_name -> Some (handle_external module_name)
   | None -> None
*)

(* The first return value is value, the second argument is side effect expressions
    Only the [unit] with no label will be ignored
    When  we are passing a boxed value to external(optional), we need
    unbox it in the first place.

    Note when optional value is not passed, the unboxed value would be
    [undefined], with the combination of `[@int]` it would be still be
    [undefined], this by default is still correct..
    {[
      (function () {
           switch (undefined) {
             case 97 :
               return "a";
             case 98 :
               return "b";

           }
         }()) === undefined
    ]}

     This would not work with [NonNullString] *)
let rec ocaml_to_js_eff =
  let dispatch_has_field
      (dispatches : (string * Melange_ffi.External_arg_spec.Arg_cst.t) list)
      (fields : J.expression list) =
    match fields with
    | { expression_desc = Str s; _ } :: _ ->
        List.exists dispatches ~f:(fun (dispatch, _) -> dispatch = s)
    | _ -> false
  in
  let splice1_single_arg ~arg_label raw_arg =
    let single_arg =
      match arg_label with
      | External_arg_spec.Arg_label.Arg_optional ->
          (* If this is an optional arg (like `?arg`), we have to potentially
             do 2 levels of unwrapping:
               - if ocaml arg is `None`, let js arg be `undefined` (no
                 unwrapping)
               - if ocaml arg is `Some x`, unwrap the arg to get the `x`, then
                 unwrap the `x` itself
                 - Here `Some x` is `x` due to the current encoding Lets inline
                   here since it depends on the runtime encoding *)
          Js_of_lam_option.option_unwrap raw_arg
      | _ -> Js_of_lam_variant.eval_as_unwrap raw_arg
    in
    (Js_of_lam_variant.Splice1 single_arg, [])
  in
  fun ~arg_label ~arg_type raw_arg ->
    let arg =
      match arg_label with
      | External_arg_spec.Arg_label.Arg_label | Arg_empty -> raw_arg
      | Arg_optional ->
          Js_of_lam_option.get_default_undefined_from_optional raw_arg
    in
    match arg_type with
    | External_arg_spec.Arg_cst _ | Fn_uncurry_arity _ -> assert false
    (* has to be preprocessed by {!Lam} module first *)
    | Extern_unit -> (
        match arg_label with
        | Arg_empty ->
            ( Js_of_lam_variant.Splice0,
              if Js_analyzer.no_side_effect_expression arg then [] else [ arg ]
            )
        | Arg_optional | Arg_label ->
            let value =
              if Js_analyzer.no_side_effect_expression arg then E.undefined
              else E.seq arg E.undefined
            in
            (Splice1 value, []))
    | Ignore ->
        ( Splice0,
          if Js_analyzer.no_side_effect_expression arg then [] else [ arg ] )
    | Poly_var { descr; spread } | Int { descr; spread } ->
        ( (if spread then Js_of_lam_variant.eval_descr arg descr
           else Splice1 (Js_of_lam_variant.eval arg descr)),
          [] )
    | Unwrap polyvar -> (
        match (polyvar, raw_arg.expression_desc) with
        | Poly_var { descr; spread = false }, Caml_block { fields; _ } ->
            if dispatch_has_field descr fields then
              Location.raise_errorf ?loc:raw_arg.loc
                "`[@mel.as ..]' can only be used with `[@mel.unwrap]' variants \
                 without a payload."
            else splice1_single_arg ~arg_label raw_arg
        | Int _, _ ->
            (* We don't support `@mel.int` with `@mel.unwrap` *)
            assert false
        | Poly_var { spread = false; _ }, _ ->
            ocaml_to_js_eff ~arg_label ~arg_type:polyvar raw_arg
        | Nothing, _ -> splice1_single_arg ~arg_label raw_arg
        | _, _ -> assert false)
    | Nothing -> (Splice1 arg, [])

let add_eff (decls, eff) e =
  ( decls,
    match eff with [] -> e | x :: xs -> E.seq (E.fuse_to_seq (x :: xs)) e )

type specs = External_arg_spec.Arg_label.t External_arg_spec.Param.t list
type exprs = E.t list

(* Keep presence information attached to each emitted argument, after ignored
   parameters, constants, and variant expansions have changed the positions. *)
type assembled_arg =
  | Required of E.t
  | Optional of { raw : E.t; arg_type : External_arg_spec.t; value : E.t }

let optional_is_present (raw : E.t) =
  match raw.expression_desc with
  | Optional_block _ | Number _ | Str _ | Unicode _ | Bool _ | Null -> true
  | _ -> false

let assemble_args =
  let value = function Required value | Optional { value; _ } -> value in
  let boxed_optional = function
    | Required _ -> assert false
    | Optional { raw; arg_type; value } -> (
        if Js_of_lam_option.is_none_static raw.expression_desc then E.undefined
        else if optional_is_present raw then E.optional_block value
        else
          match arg_type with
          | Nothing | Extern_unit -> raw
          | _ ->
              (* Transform a present value while retaining the option wrapper.
                 Capture first so effectful optional expressions run once. *)
              let id = Ident.create_local "optional" in
              let var = E.var id in
              let converted, eff =
                ocaml_to_js_eff ~arg_label:Arg_optional ~arg_type var
              in
              let converted =
                match converted with
                | Splice1 x -> x
                | Splice0 | Splice2 _ -> assert false
              in
              assert (eff = []);
              let result =
                E.econd
                  (Js_of_lam_option.is_not_none var)
                  (E.optional_block converted)
                  E.undefined
              in
              E.call
                ~info:{ arity = Full; call_info = Call_na }
                (E.ocaml_fun ~return_unit:false [ id ]
                   [ Js_stmt_make.return_stmt result ])
                [ raw ])
  in
  let rec aux ~variadic (labels : specs) (args : exprs) =
    match (labels, args) with
    | [], [] -> ([], [], [])
    | { arg_type = Arg_cst cst; _ } :: labels, args ->
        let accs, decls, eff = aux ~variadic labels args in
        (Required (Lam_compile_const.translate_arg_cst cst) :: accs, decls, eff)
    | [ _ ], [ arg ] when variadic -> (
        (* The PPX requires the final variadic argument to be an array. *)
        match arg.expression_desc with
        | Array { items; _ } ->
            (List.map items ~f:(fun item -> Required item), [], [])
        | _ -> ([ Required (E.spread arg) ], [], []))
    | { arg_label; arg_type } :: labels, arg :: args -> (
        let accs, decls, eff = aux ~variadic labels args in
        let acc, new_eff = ocaml_to_js_eff ~arg_label ~arg_type arg in
        let eff = List.append new_eff eff in
        match acc with
        | Splice0 -> (accs, decls, eff)
        | Splice1 value when arg_label = Arg_optional ->
            (Optional { raw = arg; arg_type; value } :: accs, decls, eff)
        | Splice1 value -> (Required value :: accs, decls, eff)
        | Splice2 (tag, payload, temps) ->
            (Required tag :: Required payload :: accs, temps @ decls, eff))
    | _ -> assert false
  in
  let rec trim = function
    | Optional { raw; _ } :: rest
      when Js_of_lam_option.is_none_static raw.expression_desc ->
        trim rest
    | rest -> rest
  in
  let rec split_optional acc = function
    | (Optional _ as arg) :: rest -> split_optional (arg :: acc) rest
    | prefix -> (List.rev prefix, acc)
  in
  fun ?(variadic = false)
    ?(omit_optional = true)
    (args : exprs)
    (arg_types : specs)
  ->
    let assembled, decls, eff = aux ~variadic arg_types args in
    let args =
      if variadic || not omit_optional then List.map assembled ~f:value
      else
        let reversed = trim (List.rev assembled) in
        match reversed with
        | Optional { raw; _ } :: _ when not (optional_is_present raw) ->
            let prefix, optional = split_optional [] reversed in
            List.map prefix ~f:value
            @ [
                E.spread
                  (E.runtime_call ~module_name:Js_runtime_modules.option
                     ~fn_name:"trailing_args"
                     [ E.array Immutable (List.map optional ~f:boxed_optional) ]);
              ]
        | _ -> List.rev_map reversed ~f:value
    in
    (* Unlabelled unit parameters were erased above. A remaining singleton
       unit is a real JS argument, including after variadic expansion. *)
    let args =
      match args with
      | [ { J.expression_desc = Undefined { is_unit = true }; _ } ] ->
          [ E.undefined ]
      | _ -> args
    in
    (args, (decls, eff))

let translate_scoped_module_val
    (module_name : External_ffi_types.External_module_name.t option)
    (fn : string) (scopes : string list) ~dynamic_import =
  match module_name with
  | Some { bundle; module_bind_name } -> (
      match scopes with
      | [] ->
          let default = fn = Js_dump_lit.default in
          let id =
            Lam_compile_env.add_js_module module_bind_name bundle ~default
              ~dynamic_import
          in
          E.external_var_field ~dynamic_import ~external_name:bundle ~field:fn
            ~default id
      | x :: rest ->
          let default =
            (* TODO: what happens when scope contains "default"? *)
            false
          in
          let id =
            Lam_compile_env.add_js_module module_bind_name bundle ~default
              ~dynamic_import
          in
          let init =
            E.external_var_field ~dynamic_import ~external_name:bundle ~field:x
              ~default id
          in
          let expr = List.fold_left rest ~init ~f:E.dot in
          E.dot expr fn)
  | None -> (
      (*  no [@@module], assume it's global *)
      match scopes with
      | [] -> E.js_global fn
      | x :: rest ->
          let expr =
            let init = E.js_global x in
            List.fold_left rest ~init ~f:E.dot
          in
          E.dot expr fn)

let translate_ffi :
    Lam_compile_context.t ->
    External_arg_spec.Arg_label.t External_arg_spec.Param.t list ->
    External_ffi_types.External_spec.t ->
    J.expression list ->
    dynamic_import:bool ->
    J.block * J.expression =
  let js_send_self_and_args =
    let rec aux ~self_idx args specs (acc_args, acc_specs, cur_idx) =
      match (args, specs) with
      | [], [] -> assert false
      | ( args,
          (* constant args get elided from the `external type` but not the arg
             specs. *)
          ({ External_arg_spec.Param.arg_type = Arg_cst cst; _ } as spec)
          :: specs ) ->
          if self_idx = cur_idx then
            ( Lam_compile_const.translate_arg_cst cst,
              List.rev_append acc_args args,
              List.rev_append acc_specs specs )
          else
            aux ~self_idx args specs (acc_args, spec :: acc_specs, cur_idx + 1)
      | self :: args, spec :: specs ->
          if self_idx = cur_idx then
            (* PR2162 [self_type] more checks in syntax:
                 - should not be [@as] *)
            ( self,
              List.rev_append acc_args args,
              List.rev_append acc_specs specs )
          else
            aux ~self_idx args specs
              (self :: acc_args, spec :: acc_specs, cur_idx + 1)
      | [], _ :: _ | _ :: _, [] -> assert false
    in
    fun args arg_types ~self_idx -> aux args arg_types ~self_idx ([], [], 0)
  in
  let translate_scoped_access scopes obj =
    match scopes with
    | [] -> obj
    | x :: xs -> List.fold_left ~f:E.dot ~init:(E.dot obj x) xs
  in
  let process_send ~new_ self name args =
    match new_ with
    | true -> E.new_ (E.dot self name) args
    | false ->
        E.call
          ~info:{ arity = Full; call_info = Call_na }
          (E.dot self name) args
  in
  fun cxt arg_types ffi args ~dynamic_import ->
    match ffi with
    | Js_call
        { external_module_name = module_name; name = fn; variadic; scopes } -> (
        let fn =
          translate_scoped_module_val module_name fn scopes ~dynamic_import
        in
        match (arg_types, args) with
        | _ :: _, [] ->
            (* We end up here in the following case:

                external x : ('a -> 'a array[@u]) = "x"
                let x = x

               An uncurried external being used as an OCaml value:
                 - arg types were extracted to process attributes, but there
                   are no args since the function is being used as a value.
            *)
            ([], fn)
        | _ ->
            let args, eff = assemble_args ~variadic args arg_types in
            add_eff eff
            @@ E.call ~info:{ arity = Full; call_info = Call_na } fn args)
    | Js_module_as_fn { external_module_name; variadic } ->
        let fn = external_var ~dynamic_import external_module_name in
        let args, eff = assemble_args ~variadic args arg_types in
        add_eff eff
        @@ E.call ~info:{ arity = Full; call_info = Call_na } fn args
    | Js_new { external_module_name = module_name; name = fn; variadic; scopes }
      ->
        let fn =
          translate_scoped_module_val module_name fn scopes ~dynamic_import
        in
        let args, eff = assemble_args ~variadic args arg_types in
        add_eff eff (E.new_ fn args)
    | Js_send { variadic; name; self_idx; scopes; new_ } ->
        let self, args, arg_types =
          js_send_self_and_args args arg_types ~self_idx
        in
        let args, eff = assemble_args ~variadic args arg_types in
        let self = translate_scoped_access scopes self in
        add_eff eff (process_send ~new_ self name args)
    | Js_module_as_var module_name ->
        ([], external_var ~dynamic_import module_name)
    | Js_var { name; external_module_name; scopes } ->
        (* TODO #11
           1. check args -- error checking
           2. support [@@scope "window"]
           we need know whether we should call [add_js_module] or not
        *)
        ( [],
          translate_scoped_module_val external_module_name name scopes
            ~dynamic_import )
    | Js_module_as_class module_name ->
        let fn = external_var ~dynamic_import module_name in
        let args, eff = assemble_args args arg_types in
        (* TODO: fix in rest calling convention *)
        add_eff eff
          ((match cxt.continuation with
           | Declare (let_kind, id) ->
               cxt.continuation <- Declare (let_kind, Ident.make_js_object id)
           | Assign id -> cxt.continuation <- Assign (Ident.make_js_object id)
           | EffectCall _ | NeedValue _ -> ());
           E.new_ fn args)
    | Js_get { name; scopes } ->
        let args, cur_eff = assemble_args ~omit_optional:false args arg_types in
        add_eff cur_eff
          (match args with
          | [ obj ] ->
              let obj = translate_scoped_access scopes obj in
              E.dot obj name
          | _ -> assert false)
        (* Note these assertion happens in call site *)
    | Js_set { name; scopes } ->
        (* assert (js_splice = false) ;  *)
        let args, cur_eff = assemble_args ~omit_optional:false args arg_types in
        add_eff cur_eff
          (match (args, arg_types) with
          | [ obj; v ], _ ->
              let obj = translate_scoped_access scopes obj in
              E.assign (E.dot obj name) v
          | _ -> assert false)
    | Js_get_index { scopes } ->
        let args, cur_eff = assemble_args ~omit_optional:false args arg_types in
        add_eff cur_eff
          (match args with
          | [ obj; v ] -> E.array_index (translate_scoped_access scopes obj) v
          | _ -> assert false)
    | Js_set_index { scopes } ->
        let args, cur_eff = assemble_args ~omit_optional:false args arg_types in
        add_eff cur_eff
          (match args with
          | [ obj; v; value ] ->
              E.assign
                (E.array_index (translate_scoped_access scopes obj) v)
                value
          | _ -> assert false)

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
  let js_type_number = "number"
  let js_type_string = "string"
  let js_type_object = "object"
  let js_type_function = "function"
  let js_type_boolean = "boolean"
  let create = "create" (* {!Caml_exceptions.create}*)
  let imul = "imul" (* signed int32 mul *)
  let resolve = "resolve"
  let hd = "hd"
  let tl = "tl"
  let pure = "@__PURE__"
end

let no_side_effect = Js_analyzer.no_side_effect_expression

type t = J.expression

let make_expression ?loc ?comment desc =
  { J.expression_desc = desc; comment; loc }

(*
  [remove_pure_sub_exp x]
  Remove pure part of the expression (minor optimization)
  and keep the non-pure part while preserve the semantics
  (modulo return value)
  It will return None if  [x] is pure
 *)
let rec remove_pure_sub_exp (x : t) =
  match x.expression_desc with
  | Var _ | Str _ | Unicode _ | Number _ -> None (* Can be refined later *)
  | Array_index { expr = a; index = b } -> (
      match (remove_pure_sub_exp a, remove_pure_sub_exp b) with
      | None, None -> None
      | _ -> Some x)
  | Array { items = xs; _ } ->
      if List.for_all ~f:(fun x -> Option.is_none (remove_pure_sub_exp x)) xs
      then None
      else Some x
  | Seq (a, b) -> (
      match (remove_pure_sub_exp a, remove_pure_sub_exp b) with
      | None, None -> None
      | Some u, Some v -> Some { x with expression_desc = Seq (u, v) }
      (* may still have some simplification*)
      | None, (Some _ as v) -> v
      | (Some _ as u), None -> u)
  | _ -> Some x

(* let mk ?loc ?comment exp : t =
   {expression_desc = exp ; comment  } *)

let var ?loc ?comment id : t = make_expression ?loc ?comment (Var (Id id))

(* only used in property access,
    Invariant: it should not call an external module .. *)

let js_global ?loc ?comment (v : string) = var ?loc ?comment (Ident.create_js v)
let undefined : t = make_expression (Undefined { is_unit = false })
let nil : t = make_expression Null

let call ?loc ?comment ~info e0 args : t =
  make_expression ?loc ?comment (Call { expr = e0; args; info })

let spread e : t = make_expression (Spread e)

(* TODO: optimization when es is known at compile time
    to be an array *)
let flat_call ?loc ?comment e0 es : t =
  make_expression ?loc ?comment (FlatCall { expr = e0; args = es })

let runtime_var_dot ?loc ?comment (module_name : Js_runtime_modules.t)
    (field : string) : J.expression =
  make_expression ?loc ?comment
    (Var
       (Qualified
          ( {
              id = Js_runtime_modules.ident module_name;
              kind = Runtime;
              dynamic_import = false;
            },
            Some field )))

let ml_var_dot ?loc ?comment ~dynamic_import (id : Ident.t) e : J.expression =
  make_expression ?loc ?comment
    (Var (Qualified (Lam_module_ident.of_ml ~dynamic_import id, Some e)))

(**
   module as a value
   {[
     var http = require("http")
   ]}
*)
let external_var_field ?loc ?comment ~external_name:name ~dynamic_import
    (id : Ident.t) ~field ~default : t =
  make_expression ?loc ?comment
    (Var
       (Qualified
          ( Lam_module_ident.external_ id ~dynamic_import ~name ~default,
            Some field )))

let external_var ?loc ?comment ~external_name ~dynamic_import (id : Ident.t) : t
    =
  make_expression ?loc ?comment
    (Var
       (Qualified
          ( Lam_module_ident.external_ id ~dynamic_import ~name:external_name
              ~default:false,
            None )))

let ml_module_as_var ?loc ?comment ~dynamic_import (id : Ident.t) : t =
  make_expression ?loc ?comment
    (Var (Qualified (Lam_module_ident.of_ml ~dynamic_import id, None)))

(* Static_index .....................*)
let runtime_call ~module_name ~fn_name args =
  call ~info:Js_call_info.builtin_runtime_call
    (runtime_var_dot module_name fn_name)
    args

let pure_runtime_call ~module_name ~fn_name args =
  call ~comment:L.pure ~info:Js_call_info.builtin_runtime_call
    (runtime_var_dot module_name fn_name)
    args

let runtime_ref module_name fn_name = runtime_var_dot module_name fn_name
let str ?loc ?comment s : t = make_expression ?loc ?comment (Str s)
let unicode ?loc ?comment s : t = make_expression ?loc ?comment (Unicode s)
let module_ ?loc ?comment id : t = make_expression ?loc ?comment (Module id)

let raw_js_code ?loc ?comment info s : t =
  make_expression ?loc ?comment
    (Raw_js_code
       {
         code =
           (* FIXME: save one allocation
              trim can not be done before syntax checking
              otherwise location is incorrect *)
           String.trim s;
         code_info = info;
       })

let array ?loc ?comment mt es : t =
  make_expression ?loc ?comment (Array { items = es; mutable_flag = mt })

let optional_block e : J.expression =
  make_expression (Optional_block (e, false))

let optional_not_nest_block e : J.expression =
  make_expression (Optional_block (e, true))

(* used in normal property
    like [e.length], no dependency introduced *)
let dot ?loc ?comment (e0 : t) (e1 : string) : t =
  make_expression ?loc ?comment
    (Static_index { expr = e0; field = e1; pos = None })

let ffi_get expr field = make_expression (Ffi_get { expr; field })
let ffi_get_index expr index = make_expression (Ffi_get_index { expr; index })

let module_access (e : t) (name : string) (pos : int32) =
  let name = Ident.convert name in
  match e.expression_desc with
  | Caml_block { fields = l; _ } when no_side_effect e -> (
      match List.nth l (Int32.to_int pos) with
      | x -> x
      | exception Failure _ ->
          make_expression
            (Static_index { expr = e; field = name; pos = Some pos }))
  | _ ->
      make_expression (Static_index { expr = e; field = name; pos = Some pos })

let make_block ?loc ?comment (tag : t) (tag_info : J.tag_info) (fields : t list)
    (mutable_flag : J.mutable_flag) : t =
  make_expression ?loc ?comment
    (Caml_block { fields; mutable_flag; tag; tag_info })

(* ATTENTION: this is relevant to how we encode string, boolean *)
let typeof ?loc ?comment (e : t) : t =
  match e.expression_desc with
  | (Number _ | Length _) when no_side_effect e -> str ?comment L.js_type_number
  | Str _ | Unicode _ -> str ?comment L.js_type_string
  | Array _ when no_side_effect e -> str ?comment L.js_type_object
  | Bool _ -> str ?comment L.js_type_boolean
  | _ -> make_expression ?loc ?comment (Typeof e)

let new_ ?loc ?comment e0 args : t =
  make_expression ?loc ?comment (New { expr = e0; args })

let unit : t = make_expression (Undefined { is_unit = true })

(* let math ?loc ?comment v args  : t =
   make_expression ?loc ?comment (Math(v,args)) *)

(* we can do constant folding here, but need to make sure the result is consistent
   {[
     let f x = string_of_int x
     ;; f 3
   ]}
   {[
     string_of_int 3
   ]}
   Used in [string_of_int] and format "%d"
   TODO: optimize
*)

let fun_ ?loc ?comment ?immutable_mask ~method_ ~return_unit params block : t =
  make_expression ?loc ?comment
    (Fun
       {
         method_;
         params;
         body = block;
         env = Js_fun_env.make ?immutable_mask (List.length params);
         return_unit;
       })

let ocaml_fun ?loc ?comment ?immutable_mask ~return_unit params block : t =
  fun_ ?loc ?comment ?immutable_mask ~return_unit params block ~method_:false

let method_ ?loc ?comment ?immutable_mask ~return_unit params block : t =
  fun_ ?loc ?comment ?immutable_mask ~return_unit params block ~method_:true

(* The placeholder updated by Caml_obj.update_dummy must have the same
   representation as the final block. *)
let dummy_obj ?loc ?comment (info : Lam.Tag_info.t) : t =
  let is_array =
    match info with
    | Blk_record fields -> Lam.Tag_info.record_is_array fields
    | Blk_module _ | Blk_constructor _ | Blk_record_inlined _ | Blk_poly_var
    | Blk_extension _ | Blk_record_ext _ ->
        false
    | Blk_tuple | Blk_array | Blk_na _ | Blk_class | Blk_module_export -> true
  in
  make_expression ?loc ?comment
    (if is_array then Array { items = []; mutable_flag = Mutable }
     else Object [])

(* TODO: complete
    pure ...
*)
let rec seq ?loc ?comment (e0 : t) (e1 : t) : t =
  match (e0.expression_desc, e1.expression_desc) with
  | ( ( Seq (a, { expression_desc = Number _ | Undefined _; _ })
      | Seq ({ expression_desc = Number _ | Undefined _; _ }, a) ),
      _ ) ->
      seq ?comment a e1
  | _, Seq ({ expression_desc = Number _ | Undefined _; _ }, a) ->
      (* Return value could not be changed*)
      seq ?comment e0 a
  | _, Seq (a, ({ expression_desc = Number _ | Undefined _; _ } as v)) ->
      (* Return value could not be changed*)
      seq ?comment (seq e0 a) v
  | (Number _ | Var _ | Undefined _), _ -> e1
  | _ -> make_expression ?loc ?comment (Seq (e0, e1))

let fuse_to_seq (xs : t Nonempty_list.t) =
  match xs with [ x ] -> x | x :: xs -> List.fold_left ~f:seq ~init:x xs

(* let empty_string_literal : t =
   make_expression (Str (true,"")) *)

let zero_int_literal : t = make_expression (Number (Int { i = 0l; c = None }))
let one_int_literal : t = make_expression (Number (Int { i = 1l; c = None }))
let two_int_literal : t = make_expression (Number (Int { i = 2l; c = None }))
let three_int_literal : t = make_expression (Number (Int { i = 3l; c = None }))
let four_int_literal : t = make_expression (Number (Int { i = 4l; c = None }))
let five_int_literal : t = make_expression (Number (Int { i = 5l; c = None }))
let six_int_literal : t = make_expression (Number (Int { i = 6l; c = None }))
let seven_int_literal : t = make_expression (Number (Int { i = 7l; c = None }))
let eight_int_literal : t = make_expression (Number (Int { i = 8l; c = None }))
let nine_int_literal : t = make_expression (Number (Int { i = 9l; c = None }))

let obj_int_tag_literal : t =
  make_expression (Number (Int { i = 248l; c = None }))

let int ?loc ?comment ?c i : t =
  make_expression ?loc ?comment (Number (Int { i; c }))

let small_int i : t =
  match i with
  | 0 -> zero_int_literal
  | 1 -> one_int_literal
  | 2 -> two_int_literal
  | 3 -> three_int_literal
  | 4 -> four_int_literal
  | 5 -> five_int_literal
  | 6 -> six_int_literal
  | 7 -> seven_int_literal
  | 8 -> eight_int_literal
  | 9 -> nine_int_literal
  | 248 -> obj_int_tag_literal
  | i -> int (Int32.of_int i)

(* var (Jident.create_js "true") *)
let true_ : t = make_expression (Bool true)
let false_ : t = make_expression (Bool false)
let bool v = if v then true_ else false_

let as_value ?comment modifier =
  match modifier with
  | Lambda.String s -> str ?comment s
  | Int i ->
      let exp = small_int i in
      { exp with comment }
  | Bool b ->
      let exp = bool b in
      { exp with comment }
  | Null -> { nil with comment }
  | Undefined -> { undefined with comment }

let array_index ?loc ?comment (e0 : t) (e1 : t) : t =
  match (e0.expression_desc, e1.expression_desc) with
  | Array { items = l; _ }, Number (Int { i; _ })
  (* Float i -- should not appear here *)
    when no_side_effect e0 -> (
      match List.nth l (Int32.to_int i) with
      | exception Failure _ ->
          make_expression ?loc ?comment (Array_index { expr = e0; index = e1 })
      | x -> x (* FIX #3084 *))
  | _ -> make_expression ?loc ?comment (Array_index { expr = e0; index = e1 })

let array_index_by_int ?loc ?comment (e : t) (pos : int32) : t =
  match e.expression_desc with
  | Array { items = l; _ } (* Float i -- should not appear here *)
  | Caml_block { fields = l; _ }
    when no_side_effect e -> (
      match List.nth l (Int32.to_int pos) with
      | x -> x
      | exception Failure _ ->
          make_expression ?loc
            (Array_index { expr = e; index = int ?comment pos }))
  | _ ->
      make_expression ?loc (Array_index { expr = e; index = int ?comment pos })

let record_access (e : t) (name : string) (pos : int32) =
  match e.expression_desc with
  | Array { items = l; _ } (* Float i -- should not appear here *)
  | Caml_block { fields = l; _ }
    when no_side_effect e -> (
      match List.nth l (Int32.to_int pos) with
      | x -> x
      | exception Failure _ ->
          make_expression
            (Static_index { expr = e; field = name; pos = Some pos }))
  | _ ->
      make_expression (Static_index { expr = e; field = name; pos = Some pos })

(* The same as {!record_access} except tag*)
let inline_record_access = record_access
let noncons_pos pos = "_" ^ Int32.to_string pos

let cons_pos pos =
  match pos with 0l -> L.hd | 1l -> L.tl | _ -> noncons_pos pos

let variant_pos ~constr pos =
  match Js_op.is_cons constr with
  | true -> cons_pos pos
  | false -> noncons_pos pos

let variant_access (e : t) (pos : int32) =
  inline_record_access e (noncons_pos pos) pos

let cons_access (e : t) (pos : int32) =
  inline_record_access e (cons_pos pos) pos

let poly_var_tag_access (e : t) =
  match e.expression_desc with
  | Caml_block { fields = l; _ } when no_side_effect e -> (
      match l with x :: _ -> x | [] -> assert false)
  | _ ->
      make_expression
        (Static_index
           { expr = e; field = Js_dump_lit.polyvar_hash; pos = Some 0l })

let poly_var_value_access (e : t) =
  match e.expression_desc with
  | Caml_block { fields = l; _ } when no_side_effect e -> (
      match l with _ :: v :: _ -> v | _ -> assert false)
  | _ ->
      make_expression
        (Static_index
           { expr = e; field = Js_dump_lit.polyvar_value; pos = Some 1l })

let extension_access (e : t) ?name (pos : int32) : t =
  match e.expression_desc with
  | Array { items = l; _ } (* Float i -- should not appear here *)
  | Caml_block { fields = l; _ }
    when no_side_effect e -> (
      match List.nth l (Int32.to_int pos) with
      | x -> x
      | exception Failure _ ->
          let name =
            match name with Some n -> n | None -> "_" ^ Int32.to_string pos
          in
          make_expression
            (Static_index { expr = e; field = name; pos = Some pos }))
  | _ ->
      let name =
        match name with Some n -> n | None -> "_" ^ Int32.to_string pos
      in
      make_expression (Static_index { expr = e; field = name; pos = Some pos })

let string_index ?loc ?comment (e0 : t) (e1 : t) : t =
  match (e0.expression_desc, e1.expression_desc) with
  | Str s, Number (Int { i; _ }) ->
      (* Don't optimize {j||j} *)
      let i = Int32.to_int i in
      if i >= 0 && i < String.length s then
        (* TODO: check exception when i is out of range..
           RangeError?
        *)
        str (String.make 1 s.[i])
      else
        make_expression ?loc ?comment (String_index { expr = e0; index = e1 })
  | _ -> make_expression ?loc ?comment (String_index { expr = e0; index = e1 })

let rec triple_equal ?loc ?comment (e0 : t) (e1 : t) : t =
  match (e0.expression_desc, e1.expression_desc) with
  | ( (Null | Undefined _),
      ( Char_of_int _ | Char_to_int _ | Bool _ | Number _ | Typeof _ | Fun _
      | Array _ | Caml_block _ ) )
    when no_side_effect e1 ->
      false_ (* TODO: rename it as [caml_false] *)
  | ( ( Char_of_int _ | Char_to_int _ | Bool _ | Number _ | Typeof _ | Fun _
      | Array _ | Caml_block _ ),
      (Null | Undefined _) )
    when no_side_effect e0 ->
      false_
  | Char_to_int a, Char_to_int b -> triple_equal ?comment a b
  | Char_to_int a, Number (Int { i = _; c = Some v })
  | Number (Int { i = _; c = Some v }), Char_to_int a ->
      triple_equal ?comment a (str (String.make 1 v))
  | Unicode x, Unicode y -> bool (String.equal x y)
  | Number (Int { i = i0; _ }), Number (Int { i = i1; _ }) -> bool (i0 = i1)
  | Char_of_int a, Char_of_int b | Optional_block (a, _), Optional_block (b, _)
    ->
      triple_equal ?comment a b
  | Undefined _, Optional_block _
  | Optional_block _, Undefined _
  | Null, Undefined _
  | Undefined _, Null
    when no_side_effect e0 && no_side_effect e1 ->
      false_
  | Null, Null | Undefined _, Undefined _ -> true_
  | _ ->
      make_expression ?loc ?comment
        (Bin { op = EqEqEq; expr1 = e0; expr2 = e1 })

let bin ?loc ?comment (op : J.binop) (e0 : t) (e1 : t) : t =
  match (op, e0.expression_desc, e1.expression_desc) with
  | EqEqEq, _, _ -> triple_equal ?comment e0 e1
  | Ge, Length { expr = e; _ }, Number (Int { i = 0l; _ }) when no_side_effect e
    ->
      true_ (* x.length >=0 | [x] is pure  -> true*)
  | Gt, Length _, Number (Int { i = 0l; _ }) ->
      (* [e] is kept so no side effect check needed *)
      make_expression ?loc ?comment
        (Bin { op = NotEqEq; expr1 = e0; expr2 = e1 })
  | _ -> make_expression ?loc ?comment (Bin { op; expr1 = e0; expr2 = e1 })

let assign ?loc ?comment e0 e1 : t = bin ?loc ?comment Eq e0 e1

let assign_by_exp (e : t) index value : t =
  match e.expression_desc with
  | Array _
  (* Temporary block -- address not held
     Optimize cases like this which is really rare
     {[
      (ref x) :=  3
     ]}
  *)
  | Caml_block _
    when no_side_effect e && no_side_effect index ->
      value
  | _ -> assign (make_expression (Array_index { expr = e; index })) value

let assign_by_int ?loc ?comment e0 (index : int32) value =
  assign_by_exp e0 (int ?loc ?comment index) value

let record_assign (e : t) (pos : int32) (name : string) (value : t) =
  match e.expression_desc with
  | Array _
  (*
     Temporary block -- address not held
     Optimize cases like this which is really
     rare {[
      (ref x) :=  3
     ]}
      *)
  | Caml_block _
    when no_side_effect e ->
      value
  | _ ->
      assign
        (make_expression
           (Static_index { expr = e; field = name; pos = Some pos }))
        value

let extension_assign = record_assign

(* This is a property access not external module *)

let array_length =
  let fallback ?loc ?comment e =
    make_expression ?loc ?comment (Length { expr = e; length_object = Array })
  in
  let rec loop loc comment e length = function
    | [] -> int ?comment (Int32.of_int length)
    | item :: items ->
        if no_side_effect item then loop loc comment e (length + 1) items
        else fallback ?loc ?comment e
  in
  fun ?loc ?comment (e : t) : t ->
    match e.expression_desc with
    (* TODO: use array instead? *)
    | Array { items; _ } | Caml_block { fields = items; _ } ->
        loop loc comment e 0 items
    | _ -> fallback ?loc ?comment e

let string_length ?loc ?comment (e : t) : t =
  match e.expression_desc with
  | Str v -> int ?comment (Int32.of_int (String.length v))
  (* No optimization for {j||j}*)
  | _ ->
      make_expression ?loc ?comment
        (Length { expr = e; length_object = String })

let function_length ?loc ?comment (e : t) : t =
  match e.expression_desc with
  | Fun { method_; env; _ } ->
      let params_length = Js_fun_env.get_length env in
      int ?comment
        (Int32.of_int (if method_ then params_length - 1 else params_length))
  | _ ->
      make_expression ?loc ?comment
        (Length { expr = e; length_object = Function })

let char_to_int ?loc ?comment (v : t) : t =
  match v.expression_desc with
  | Str x ->
      (* No optimization for .. *)
      assert (String.length x = 1);
      int ~comment:(Printf.sprintf "%S" x) (Int32.of_int @@ Char.code x.[0])
  | Char_of_int v -> v
  | _ -> make_expression ?loc ?comment (Char_to_int v)

let rec string_append ?loc ?comment (e : t) (el : t) : t =
  match (e.expression_desc, el.expression_desc) with
  | Str "", Str a | Str a, Str "" -> str ?comment a
  | ( Str "",
      String_append { prefix = { expression_desc = Str a; _ }; suffix = b } )
  | ( String_append { prefix = { expression_desc = Str a; _ }; suffix = b },
      Str "" ) ->
      string_append ?comment (str a) b
  | ( Str _,
      String_append { prefix = { expression_desc = Str ""; _ }; suffix = b } )
    ->
      string_append ?comment e b
  | ( String_append { prefix = { expression_desc = Str ""; _ }; suffix = a },
      Str _ ) ->
      string_append ?comment a el
  | Str a, String_append { prefix = { expression_desc = Str b; _ }; suffix = c }
    ->
      string_append ?comment (str (a ^ b)) c
  | String_append { prefix = c; suffix = { expression_desc = Str b; _ } }, Str a
    ->
      string_append ?comment c (str (b ^ a))
  | ( String_append { prefix = a; suffix = { expression_desc = Str b; _ } },
      String_append { prefix = { expression_desc = Str c; _ }; suffix = d } ) ->
      string_append ?comment (string_append a (str (b ^ c))) d
  | Str a, Str b -> str ?comment (a ^ b)
  | _, _ ->
      make_expression ?loc ?comment (String_append { prefix = e; suffix = el })

let obj ?loc ?comment properties : t =
  make_expression ?loc ?comment (Object properties)

(* currently only in method call, no dependency introduced
*)

(** Arith operators *)
(* Static_index .....................**)

let float ?loc ?comment f : t =
  make_expression ?loc ?comment (Number (Float { f }))

let negative_zero_float_lit : t = make_expression (Number (Float { f = "-0." }))
let float_mod ?loc ?comment e1 e2 : J.expression = bin ?loc ?comment Mod e1 e2

let str_equal (str0 : J.expression_desc) (str1 : J.expression_desc) =
  match (str0, str1) with
  | Str txt0, Str txt1 | Unicode txt0, Unicode txt1 ->
      if String.equal txt0 txt1 then Some true
      else if
        Melange_ffi.Utf8_string.simple_comparison txt0
        && Melange_ffi.Utf8_string.simple_comparison txt1
      then Some false
      else None
  | Str _, Unicode _ | Unicode _, Str _ -> None
  | _ -> None

(* TODO: Constant folding, Google Closure will do that?,
   Even if Google Clsoure can do that, we will see how it interact with other
   optimizations
   We wrap all boolean functions here, since OCaml boolean is a
   bit different from Javascript, so that we can change it in the future

   {[ a && (b && c) === (a && b ) && c ]}
     is not used: benefit is not clear
     | Int_of_boolean e10, Bin(And, {expression_desc = Int_of_boolean e20 }, e3)
      ->
      and_ ?comment
        { e1 with expression_desc
                  =
                    J.Int_of_boolean make_expression (Bin (And, e10,e20))
        }
        e3
   Note that
   {[ "" && 3 ]}
     return  "" instead of false, so [e1] is indeed useful
   optimization if [e1 = e2], then and_ e1 e2 -> e2
     be careful for side effect
*)

(* When x === literal, typeof x is known. Only combine reads of the same
   local variable, since other reads can have effects. *)
let simplify_typeof_guard (op : J.binop) (guard : t) (test : t) ~default =
  match (guard.expression_desc, test.expression_desc) with
  | ( Bin
        {
          op = (EqEqEq | NotEqEq) as cmp;
          expr1 =
            { expression_desc = Typeof { expression_desc = Var (Id x); _ }; _ };
          expr2 = { expression_desc = Str typ; _ };
        },
      Bin { op = test_op; expr1 = { expression_desc = Var (Id y); _ }; expr2 } )
    when Ident.same x y && not (Ident.is_js_or_global x) -> (
      let simplify kind =
        let holds = Bool.equal (cmp = EqEqEq) (String.equal typ kind) in
        match (op, test_op) with
        | And, EqEqEq -> if holds then test else false_
        | Or, NotEqEq -> if holds then true_ else test
        | And, NotEqEq when not holds -> guard
        | Or, EqEqEq when holds -> guard
        | _ -> default
      in
      match expr2.expression_desc with
      | Bool _ -> simplify L.js_type_boolean
      | Str _ | Unicode _ -> simplify L.js_type_string
      | Number _ -> simplify L.js_type_number
      | Null -> simplify L.js_type_object
      | Undefined _ -> simplify "undefined"
      | _ -> default)
  | _ -> default

let and_ ?loc ?comment (e1 : t) (e2 : t) : t =
  match (e1.expression_desc, e2.expression_desc) with
  | Var i, Var j when Js_analyzer.same_vident i j -> e1
  | Var i, Bin { op = And; expr1 = { expression_desc = Var j; _ }; _ }
    when Js_analyzer.same_vident i j ->
      e2
  | ( Var i,
      Bin { op = And; expr1 = l; expr2 = { expression_desc = Var j; _ } as r } )
    when Js_analyzer.same_vident i j ->
      { e2 with expression_desc = Bin { op = And; expr1 = r; expr2 = l } }
  | ( Bin
        {
          op = NotEqEq;
          expr1 = { expression_desc = Var i; _ };
          expr2 = { expression_desc = Undefined _; _ };
        },
      Bin
        {
          op = EqEqEq;
          expr1 = { expression_desc = Var j; _ };
          expr2 = { expression_desc = Str _ | Number _ | Unicode _; _ };
        } )
    when Js_analyzer.same_vident i j ->
      e2
  | _, _ ->
      simplify_typeof_guard And e1 e2 ~default:(bin ?loc ?comment And e1 e2)

let or_ ?loc ?comment (e1 : t) (e2 : t) =
  match (e1.expression_desc, e2.expression_desc) with
  | Var i, Var j when Js_analyzer.same_vident i j -> e1
  | Var i, Bin { op = Or; expr1 = { expression_desc = Var j; _ }; _ }
    when Js_analyzer.same_vident i j ->
      e2
  | ( Var i,
      Bin { op = Or; expr1 = l; expr2 = { expression_desc = Var j; _ } as r } )
    when Js_analyzer.same_vident i j ->
      { e2 with expression_desc = Bin { op = Or; expr1 = r; expr2 = l } }
  | _, _ -> simplify_typeof_guard Or e1 e2 ~default:(bin ?loc ?comment Or e1 e2)

(* Apply De Morgan's laws only when all leaves can be negated safely.
   Complementing a relational comparison would change the result for NaN. *)
let rec push_negation (e : t) : t option =
  match e.expression_desc with
  | Bool b -> Some (bool (Stdlib.not b))
  | Bin { op = (EqEqEq | NotEqEq) as op; expr1; expr2 } ->
      let op : J.binop = if op = EqEqEq then NotEqEq else EqEqEq in
      Some { e with expression_desc = Bin { op; expr1; expr2 } }
  | Bin { op = (And | Or) as op; expr1; expr2 } -> (
      match push_negation expr1 with
      | None -> None
      | Some expr1 -> (
          match push_negation expr2 with
          | None -> None
          | Some expr2 ->
              let op : J.binop = if op = And then Or else And in
              Some { e with expression_desc = Bin { op; expr1; expr2 } }))
  | _ -> None

(* return a value of type boolean *)
(* TODO:
     when comparison with Int
     it is right that !(x > 3 ) -> x <= 3 *)
let not (e : t) : t =
  match e.expression_desc with
  | Bin { op = And | Or; _ } -> (
      match push_negation e with
      | Some e -> e
      | None -> make_expression (Js_not e))
  | Number (Int { i; _ }) -> bool (i = 0l)
  | Js_not e -> e
  | Bool b -> if b then false_ else true_
  | Bin { op = EqEqEq; expr1 = e0; expr2 = e1 } ->
      { e with expression_desc = Bin { op = NotEqEq; expr1 = e0; expr2 = e1 } }
  | Bin { op = NotEqEq; expr1 = e0; expr2 = e1 } ->
      { e with expression_desc = Bin { op = EqEqEq; expr1 = e0; expr2 = e1 } }
  | Bin { op = Lt; expr1 = a; expr2 = b } ->
      { e with expression_desc = Bin { op = Ge; expr1 = a; expr2 = b } }
  | Bin { op = Ge; expr1 = a; expr2 = b } ->
      { e with expression_desc = Bin { op = Lt; expr1 = a; expr2 = b } }
  | Bin { op = Le; expr1 = a; expr2 = b } ->
      { e with expression_desc = Bin { op = Gt; expr1 = a; expr2 = b } }
  | Bin { op = Gt; expr1 = a; expr2 = b } ->
      { e with expression_desc = Bin { op = Le; expr1 = a; expr2 = b } }
  | _ -> make_expression (Js_not e)

let not_empty_branch (x : t) =
  match x.expression_desc with
  | Number (Int { i = 0l; _ }) | Undefined _ -> false
  | _ -> true

let rec econd ?loc ?comment (pred : t) (ifso : t) (ifnot : t) : t =
  match (pred.expression_desc, ifso.expression_desc, ifnot.expression_desc) with
  | Bool false, _, _ -> ifnot
  | Number (Int { i = 0l; _ }), _, _ -> ifnot
  | (Number _ | Array _ | Caml_block _), _, _ when no_side_effect pred ->
      ifso (* a block can not be false in OCAML, CF - relies on flow inference*)
  | Bool true, _, _ -> ifso
  | Bin { op = EqEqEq | NotEqEq; _ }, Bool true, Bool false -> pred
  | Bin { op = EqEqEq | NotEqEq; _ }, Bool false, Bool true -> not pred
  | _, Cond { pred = pred1; then_ = ifso1; else_ = ifnot1 }, _
    when Js_analyzer.eq_expression ifnot1 ifnot ->
      (* {[
           if b then (if p1 then branch_code0 else branch_code1)
           else branch_code1
         ]}
         is equivalent to
         {[
           if b && p1 then branch_code0 else branch_code1
         ]}
      *)
      econd (and_ pred pred1) ifso1 ifnot
  | _, Cond { pred = pred1; then_ = ifso1; else_ = ifnot1 }, _
    when Js_analyzer.eq_expression ifso1 ifnot ->
      econd (and_ pred (not pred1)) ifnot1 ifnot
  | _, _, Cond { pred = pred1; then_ = ifso1; else_ = ifnot1 }
    when Js_analyzer.eq_expression ifso ifso1 ->
      econd (or_ pred pred1) ifso ifnot1
  | _, _, Cond { pred = pred1; then_ = ifso1; else_ = ifnot1 }
    when Js_analyzer.eq_expression ifso ifnot1 ->
      econd (or_ pred (not pred1)) ifso ifso1
  | Js_not e, _, _ when not_empty_branch ifnot -> econd ?comment e ifnot ifso
  | ( _,
      Seq (a, { expression_desc = Undefined _; _ }),
      Seq (b, { expression_desc = Undefined _; _ }) ) ->
      seq (econd ?comment pred a b) undefined
  | ( Is_null_or_undefined { expression_desc = Var (Id id); _ },
      Bin
        {
          op = EqEqEq;
          expr1 = { expression_desc = Var (Id other); _ };
          expr2 = { expression_desc = Null | Undefined _; _ };
        },
      Bool false )
    when Ident.same id other && Bool.not (Ident.is_js_or_global id) ->
      ifso
  | ( Is_null_or_undefined { expression_desc = Var (Id id); _ },
      Bool false,
      Bin
        {
          op = EqEqEq;
          expr1 = { expression_desc = Var (Id other); _ };
          expr2 = { expression_desc = Str _ | Unicode _ | Number _ | Bool _; _ };
        } )
    when Ident.same id other && Bool.not (Ident.is_js_or_global id) ->
      (* A strict literal comparison already rejects nullish values. Only
         combine reads of a local variable, never getters or effectful calls. *)
      ifnot
  | _ when Js_analyzer.eq_expression ifso ifnot ->
      if no_side_effect pred then ifso else seq ?comment pred ifso
  | _, then_, else_ -> (
      let default =
        make_expression ?loc ?comment
          (Cond { pred; then_ = ifso; else_ = ifnot })
      in
      match (then_, else_) with
      | Bin _, Bool false -> simplify_typeof_guard And pred ifso ~default
      | Bool true, Bin _ -> simplify_typeof_guard Or pred ifnot ~default
      | _ -> default)

let rec float_equal ?loc ?comment (e0 : t) (e1 : t) : t =
  match (e0.expression_desc, e1.expression_desc) with
  | Number (Int { i = i0; _ }), Number (Int { i = i1; _ }) -> bool (i0 = i1)
  | Undefined _, Undefined _ -> true_
  (* | (Bin(Bor,
          {expression_desc = Number(Int {i = 0l; _})},
          ({expression_desc = Caml_block_tag _; _} as a ))
     |
       Bin(Bor,
           ({expression_desc = Caml_block_tag _; _} as a),
           {expression_desc = Number (Int {i = 0l; _})})),
     Number (Int {i = 0l;}) when e1.comment = None
     ->  (** (x.tag | 0) === 0  *)
     not  a *)
  | ( ( Bin
          {
            op = Bor;
            expr1 = { expression_desc = Number (Int { i = 0l; _ }); _ };
            expr2 = { expression_desc = Caml_block_tag _; _ } as a;
          }
      | Bin
          {
            op = Bor;
            expr1 = { expression_desc = Caml_block_tag _; _ } as a;
            expr2 = { expression_desc = Number (Int { i = 0l; _ }); _ };
          } ),
      Number _ ) ->
      (* for sure [i <> 0 ]*)
      (* since a is integer, if we guarantee there is no overflow
         of a
         then [a | 0] is a nop unless a is undefined
         (which is applicable when applied to tag),
         obviously tag can not be overflowed.
         if a is undefined, then [ a|0===0 ] is true
         while [a === 0 ] is not true
         [a|0 === non_zero] is false and [a===non_zero] is false
         so we can not eliminate when the tag is zero
      *)
      float_equal ?comment a e1
  | Number (Float { f = f0; _ }), Number (Float { f = f1 }) when f0 = f1 ->
      true_
  | Char_to_int a, Char_to_int b -> float_equal ?comment a b
  | Char_to_int a, Number (Int { i = _; c = Some v })
  | Number (Int { i = _; c = Some v }), Char_to_int a ->
      float_equal ?comment a (str (String.make 1 v))
  | Char_of_int a, Char_of_int b -> float_equal ?comment a b
  | _ -> bin ?loc ?comment EqEqEq e0 e1

let int_equal = float_equal

let string_equal ?loc ?comment (e0 : t) (e1 : t) : t =
  match str_equal e0.expression_desc e1.expression_desc with
  | Some b -> bool b
  | None -> bin ?loc ?comment EqEqEq e0 e1

let is_type_number ?loc ?comment (e : t) : t =
  string_equal ?loc ?comment (typeof e) (str "number")

let is_tag ?(has_null_undefined_other = (false, false, false)) (e : t) : t =
  let expr =
    match has_null_undefined_other with
    | true, false, false ->
        (* null *)
        bin EqEqEq e nil
    | true, true, false ->
        (* null + undefined *)
        or_ (bin EqEqEq e nil) (bin EqEqEq e undefined)
    | false, true, false ->
        (* undefined *)
        bin EqEqEq e undefined
    | true, true, true | true, false, true ->
        (* (null + undefined + other) || (null + other) *)
        or_ (bin EqEqEq e nil)
          (and_
             (bin NotEqEq (typeof e) (str L.js_type_object))
             (bin NotEqEq (typeof e) (str L.js_type_function)))
    | false, _, _ ->
        (* (undefined + other) || other *)
        (* bin NotEqEq (typeof e) (str L.js_type_object) *)
        and_
          (bin NotEqEq (typeof e) (str L.js_type_object))
          (bin NotEqEq (typeof e) (str L.js_type_function))
  in
  { expr with comment = Some "tag" }

let is_type_string ?loc ?comment (e : t) : t =
  string_equal ?loc ?comment (typeof e) (str "string")

(* we are calling [Caml_primitive.primitive_name], since it's under our
   control, we should make it follow the javascript name convention, and
   call plain [dot]
*)

let tag ?loc ?comment ?(name = Js_dump_lit.tag) expr : t =
  make_expression ?loc ?comment (Caml_block_tag { expr; name })

(* according to the compiler, [Btype.hash_variant],
   it's reduced to 31 bits for hash
*)
(* FIXME: unused meth_name *)
let public_method_call _meth_name obj label cache args =
  let len = List.length args in
  (* econd (int_equal (tag obj ) obj_int_tag_literal) *)
  if len <= 7 then
    runtime_call ~module_name:Js_runtime_modules.caml_oo_curry
      ~fn_name:("js" ^ string_of_int (len + 1))
      (label :: int cache :: obj :: args)
  else
    runtime_call ~module_name:Js_runtime_modules.caml_oo_curry ~fn_name:"js"
      [ label; int cache; obj; array NA (obj :: args) ]

(* TODO: handle arbitrary length of args ..
   we can reduce part of the overhead by using
   `__js` -- a easy ppx {{ x ##.hh }}
   the downside is that no way to swap ocaml/js implementation
   for object part, also need encode arity..
   how about x#|getElementById|2|
*)

(* Note that [lsr] or [bor] are js semantics *)
let rec int32_bor ?loc ?comment (e1 : J.expression) (e2 : J.expression) :
    J.expression =
  match (e1.expression_desc, e2.expression_desc) with
  | Number (Int { i = i1; _ } | Uint i1), Number (Int { i = i2; _ }) ->
      int ?comment (Int32.logor i1 i2)
  | ( _,
      Bin
        {
          op = Lsr;
          expr1 = e2;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        } ) ->
      int32_bor e1 e2
  | ( Bin
        {
          op = Lsr;
          expr1 = e1;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        },
      _ ) ->
      int32_bor e1 e2
  | ( Bin
        {
          op = Lsr;
          expr1 = _;
          expr2 = { expression_desc = Number (Int { i; _ } | Uint i); _ };
        },
      Number (Int { i = 0l; _ } | Uint 0l) )
    when i > 0l ->
      (* a >>> 3 | 0 -> a >>> 3 *)
      e1
  | ( Bin
        {
          op = Bor;
          expr1 = e1;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        },
      Number (Int { i = 0l; _ } | Uint 0l) ) ->
      int32_bor e1 e2
  | _ -> bin ?loc ?comment Bor e1 e2

(* Arithmetic operations
   TODO: distinguish between int and float
   TODO: Note that we have to use Int64 to avoid integer overflow, this is fine
   since Js only have .

   like code below
   {[
     MAX_INT_VALUE - (MAX_INT_VALUE - 100) + 20
   ]}

   {[
     MAX_INT_VALUE - x + 30
   ]}

   check: Re-association: avoid integer overflow
*)
let to_int32 ?loc ?comment (e : J.expression) : J.expression =
  int32_bor ?loc ?comment e zero_int_literal
(* TODO: if we already know the input is int32, [x|0] can be reduced into [x] *)

let uint32 ?loc ?comment n : J.expression =
  make_expression ?loc ?comment (Number (Uint n))

let string_comp (cmp : J.binop) ?loc ?comment (e0 : t) (e1 : t) =
  match (cmp, str_equal e0.expression_desc e1.expression_desc) with
  | EqEqEq, Some b -> bool b
  | NotEqEq, Some b -> bool (b = false)
  | _ -> bin ?loc ?comment cmp e0 e1

let obj_length ?loc ?comment e : t =
  to_int32 ?loc
    (make_expression ?loc ?comment
       (Length { expr = e; length_object = Caml_block }))

let compare_int_aux (cmp : Lam_compat.Integer_comparison.t) (l : int) r =
  match cmp with
  | Ceq -> l = r
  | Cne -> l <> r
  | Clt -> l < r
  | Cgt -> l > r
  | Cle -> l <= r
  | Cge -> l >= r

let int32_unsigned_to_int n =
  (* works only on 64 bit platform *)
  let i = Int32.to_int n in
  if i < 0 then i + 0x1_0000_0000 else i

let ordered_comp cmp ?loc ?comment e0 e1 =
  let jsop =
    match cmp with
    | Lam_compat.Integer_comparison.Ceq -> Js_op.Binop.EqEqEq (* comparison *)
    | Cne -> NotEqEq
    | Clt -> Lt
    | Cgt -> Gt
    | Cle -> Le
    | Cge -> Ge
  in
  bin ?loc ?comment jsop e0 e1

(* JavaScript comparisons can receive NaN. Keep them distinct from ordered
   integer comparisons so logical negation cannot reverse the relation. *)
let js_comp cmp ?loc ?comment e0 e1 =
  let op =
    match cmp with
    | Lam_compat.Integer_comparison.Ceq -> Js_op.Binop.EqEqEq
    | Cne -> NotEqEq
    | Clt -> Float_lt
    | Cgt -> Float_gt
    | Cle -> Float_le
    | Cge -> Float_ge
  in
  bin ?loc ?comment op e0 e1

let rec int_comp (cmp : Lam_compat.Integer_comparison.t) ?loc ?comment (e0 : t)
    (e1 : t) =
  match (cmp, e0.expression_desc, e1.expression_desc) with
  | _, Number ((Int _ | Uint _) as l), Number ((Int _ | Uint _) as r) ->
      let l =
        match l with
        | Uint l -> int32_unsigned_to_int l
        | Int { i = l; _ } -> Int32.to_int l
        | _ -> assert false
      in
      let r =
        match r with
        | Uint l -> int32_unsigned_to_int l
        | Int { i = l; _ } -> Int32.to_int l
        | _ -> assert false
      in
      bool (compare_int_aux cmp l r)
  | ( _,
      Call
        {
          expr =
            {
              expression_desc =
                Var
                  (Qualified
                     ( { kind = Runtime; _ },
                       Some ("caml_int_compare" | "caml_bool_compare") ));
              _;
            };
          args = [ l; r ];
          _;
        },
      Number (Int { i = 0l; _ }) ) ->
      int_comp cmp l r (* = 0 > 0 < 0 *)
  | (Ceq, Optional_block _, Undefined _ | Ceq, Undefined _, Optional_block _)
    when no_side_effect e0 && no_side_effect e1 ->
      false_
  | Ceq, _, _ -> int_equal e0 e1
  | Cne, Optional_block _, Undefined _
  | Cne, Undefined _, Optional_block _
  | Cne, Caml_block _, Number _
  | Cne, Number _, Caml_block _
    when no_side_effect e0 && no_side_effect e1 ->
      true_
  | _ -> ordered_comp ?loc ?comment cmp e0 e1

let bool_comp (cmp : Lam_compat.Integer_comparison.t) ?loc ?comment (e0 : t)
    (e1 : t) =
  match (e0, e1) with
  | { expression_desc = Bool l; _ }, { expression_desc = Bool r; _ } ->
      bool
        (match cmp with
        | Ceq -> l = r
        | Cne -> l <> r
        | Clt -> l < r
        | Cgt -> l > r
        | Cle -> l <= r
        | Cge -> l >= r)
  | { expression_desc = Bool true; _ }, rest
  | rest, { expression_desc = Bool false; _ } -> (
      match cmp with
      | Clt -> seq rest false_
      | Cge -> seq rest true_
      | Cle | Cgt | Ceq | Cne -> ordered_comp ?loc ?comment cmp e0 e1)
  | rest, { expression_desc = Bool true; _ }
  | { expression_desc = Bool false; _ }, rest -> (
      match cmp with
      | Cle -> seq rest true_
      | Cgt -> seq rest false_
      | Clt | Cge | Ceq | Cne -> ordered_comp ?loc ?comment cmp e0 e1)
  | _, _ -> ordered_comp ?loc ?comment cmp e0 e1

let float_comp cmp ?loc ?comment e0 e1 =
  let op, negated =
    match cmp with
    | Lam_compat.Float_comparison.CFeq -> (Js_op.Binop.EqEqEq, false)
    | CFneq -> (NotEqEq, false)
    | CFlt -> (Float_lt, false)
    | CFnlt -> (Float_lt, true)
    | CFgt -> (Float_gt, false)
    | CFngt -> (Float_gt, true)
    | CFle -> (Float_le, false)
    | CFnle -> (Float_le, true)
    | CFge -> (Float_ge, false)
    | CFnge -> (Float_ge, true)
  in
  let comparison = bin ?loc ?comment op e0 e1 in
  if negated then not comparison else comparison

let rec int32_lsr ?loc ?comment (e1 : J.expression) (e2 : J.expression) :
    J.expression =
  let aux i1 i = uint32 (Int32.shift_right_logical i1 i) in
  match (e1.expression_desc, e2.expression_desc) with
  | Number (Int { i = i1; _ } | Uint i1), Number (Int { i = i2; _ } | Uint i2)
    ->
      aux i1 (Int32.to_int i2)
  | Bin { op = Lsr; _ }, Number (Int { i = 0l; _ } | Uint 0l) ->
      e1 (* TODO: more opportunities here *)
  | ( Bin
        {
          op = Bor;
          expr1 = e1;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        },
      Number (Int { i = 0l; _ } | Uint 0l) ) ->
      int32_lsr ?comment e1 e2
  | _, _ -> bin ?loc ?comment Lsr e1 e2 (* uint32 *)

let to_uint32 ?loc ?comment (e : J.expression) : J.expression =
  int32_lsr ?loc ?comment e zero_int_literal

(* TODO:
   we can apply a more general optimization here,
   do some algebraic rewerite rules to rewrite [triple_equal]
*)
let rec is_out ?comment (e : t) (range : t) : t =
  match (range.expression_desc, e.expression_desc) with
  | Number (Int { i = 1l; _ }), Var _ ->
      not
        (or_ (triple_equal e zero_int_literal) (triple_equal e one_int_literal))
  | ( Number (Int { i = 1l; _ }),
      ( Bin
          {
            op = Plus;
            expr1 = { expression_desc = Number (Int { i; _ }); _ };
            expr2 = { expression_desc = Var _; _ } as x;
          }
      | Bin
          {
            op = Plus;
            expr1 = { expression_desc = Var _; _ } as x;
            expr2 = { expression_desc = Number (Int { i; _ }); _ };
          } ) ) ->
      not
        (or_
           (triple_equal x (int (Int32.neg i)))
           (triple_equal x (int (Int32.sub Int32.one i))))
  | ( Number (Int { i = 1l; _ }),
      Bin
        {
          op = Minus;
          expr1 = { expression_desc = Var _; _ } as x;
          expr2 = { expression_desc = Number (Int { i; _ }); _ };
        } ) ->
      not (or_ (triple_equal x (int (Int32.add i 1l))) (triple_equal x (int i)))
  (* (x - i >>> 0 ) > k *)
  | ( Number (Int { i = k; _ }),
      Bin
        {
          op = Minus;
          expr1 = { expression_desc = Var _; _ } as x;
          expr2 = { expression_desc = Number (Int { i; _ }); _ };
        } ) ->
      or_ (int_comp Cgt x (int (Int32.add i k))) (int_comp Clt x (int i))
  | Number (Int { i = k; _ }), Var _ ->
      (* Note that js support [ 1 < x < 3],
         we can optimize it into [ not ( 0<= x <=  k)]
      *)
      or_ (int_comp Cgt e (int k)) (int_comp Clt e zero_int_literal)
  | ( _,
      Bin
        {
          op = Bor;
          expr1 =
            {
              expression_desc =
                ( Bin
                    {
                      op = Plus | Minus;
                      expr1 = { expression_desc = Number (Int { i = _; _ }); _ };
                      expr2 = { expression_desc = Var _; _ };
                    }
                | Bin
                    {
                      op = Plus | Minus;
                      expr1 = { expression_desc = Var _; _ };
                      expr2 = { expression_desc = Number (Int { i = _; _ }); _ };
                    } );
              _;
            } as e;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        } ) ->
      (* TODO: check correctness *)
      is_out ?comment e range
  | _, _ -> int_comp ?comment Cgt (to_uint32 e) range

(* Float operations also receive integer literals after [float_of_int] is
   erased. Do not wrap these constants or reassociate IEEE arithmetic. *)
let float_add ?loc ?comment e1 e2 = bin ?loc ?comment Plus e1 e2
let float_minus ?loc ?comment e1 e2 = bin ?loc ?comment Minus e1 e2
let float_neg e = float_minus negative_zero_float_lit e

let rec unchecked_int32_add ?loc ?comment (e1 : t) (e2 : t) =
  match (e1.expression_desc, e2.expression_desc) with
  | Number (Int { i; _ }), Number (Int { i = j; _ }) ->
      int ?comment (Int32.add i j)
  | _, Number (Int { i = j; c }) when j < 0l ->
      unchecked_int32_minus ?comment e1
        { e2 with expression_desc = Number (Int { i = Int32.neg j; c }) }
  | ( Bin
        {
          op = Plus;
          expr1 = a1;
          expr2 = { expression_desc = Number (Int { i = k; _ }); _ };
        },
      Number (Int { i = j; _ }) ) ->
      bin ?loc ?comment Plus a1 (int (Int32.add k j))
  (* bin ?loc ?comment Plus a1 (int (k + j)) *)
  (* TODO remove commented code  ?? *)
  (* | Bin(Plus, a0 , ({expression_desc = Number (Int a1)}  )), *)
  (*     Bin(Plus, b0 , ({expression_desc = Number (Int b1)}  )) *)
  (*   ->  *)
  (*   bin ?loc ?comment Plus a1 (int (a1 + b1)) *)

  (* | _, Bin(Plus,  b0, ({expression_desc = Number _}  as v)) *)
  (*   -> *)
  (*     bin ?loc ?comment Plus (bin ?comment Plus e1 b0) v *)
  (* | Bin(Plus, a1 , ({expression_desc = Number _}  as v)), _ *)
  (* | Bin(Plus, ({expression_desc = Number _}  as v),a1), _ *)
  (*   ->  *)
  (*     bin ?loc ?comment Plus (bin ?comment Plus a1 e2 ) v  *)
  (* | Number _, _ *)
  (*   ->  *)
  (*     bin ?loc ?comment Plus  e2 e1 *)
  | _ -> bin ?loc ?comment Plus e1 e2

(* bin ?loc ?comment Plus e1 e2 *)
(* associative is error prone due to overflow *)
and unchecked_int32_minus ?loc ?comment (e1 : t) (e2 : t) : t =
  match (e1.expression_desc, e2.expression_desc) with
  | Number (Int { i; _ }), Number (Int { i = j; _ }) ->
      int ?comment (Int32.sub i j)
  | _ -> bin ?loc ?comment Minus e1 e2
(* bin ?loc ?comment Minus e1 e2 *)

let int32_add ?loc ?comment e1 e2 =
  to_int32 ?loc (unchecked_int32_add ?comment e1 e2)

let offset e1 (offset : int) =
  if offset = 0 then e1 else int32_add e1 (small_int offset)

let int32_minus ?loc ?comment e1 e2 : J.expression =
  to_int32 ?loc (unchecked_int32_minus ?comment e1 e2)

let float_div ?loc ?comment e1 e2 = bin ?loc ?comment Div e1 e2
let float_notequal ?loc ?comment e1 e2 = bin ?loc ?comment NotEqEq e1 e2
let int32_asr ?loc ?comment e1 e2 : J.expression = bin ?loc ?comment Asr e1 e2

(** Division by zero is undefined behavior*)
let int32_div ~checked ?loc ?comment (e1 : t) (e2 : t) : t =
  match (e1.expression_desc, e2.expression_desc) with
  | Length _, Number (Int { i = 2l; _ } | Uint 2l) ->
      int32_asr ?loc e1 one_int_literal
  | e1_desc, Number (Int { i = i1; _ }) when i1 <> 0l -> (
      match e1_desc with
      | Number (Int { i = i0; _ }) -> int ?loc (Int32.div i0 i1)
      | _ -> to_int32 ?loc (float_div ?comment e1 e2))
  | _, _ ->
      if checked then
        runtime_call ~module_name:Js_runtime_modules.int32 ~fn_name:"div"
          [ e1; e2 ]
      else to_int32 ?loc (float_div ?comment e1 e2)

let int32_mod ~checked ?loc ?comment e1 (e2 : t) : J.expression =
  match e2.expression_desc with
  | Number (Int { i; _ }) when i <> 0l -> to_int32 ?loc (bin ?comment Mod e1 e2)
  | _ ->
      if checked then
        runtime_call ~module_name:Js_runtime_modules.int32 ~fn_name:"mod_"
          [ e1; e2 ]
      else to_int32 ?loc (bin ?comment Mod e1 e2)

let float_mul ?loc ?comment e1 e2 = bin ?loc ?comment Mul e1 e2

let int32_lsl ?loc ?comment (e1 : J.expression) (e2 : J.expression) :
    J.expression =
  match (e1, e2) with
  | ( { expression_desc = Number (Int { i = i0; _ } | Uint i0); _ },
      { expression_desc = Number (Int { i = i1; _ } | Uint i1); _ } ) ->
      int ?comment (Int32.shift_left i0 (Int32.to_int i1))
  | _ -> bin ?loc ?comment Lsl e1 e2

let is_pos_pow n =
  let rec aux c (n : Int32.t) =
    if n <= 0l then -2
    else if n = 1l then c
    else if Int32.logand n 1l = 0l then aux (c + 1) (Int32.shift_right n 1)
    else -1
  in
  aux 0 n

let int32_mul ?loc ?comment (e1 : J.expression) (e2 : J.expression) :
    J.expression =
  match (e1, e2) with
  | { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ }, x
    when Js_analyzer.no_side_effect_expression x ->
      zero_int_literal
  | x, { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ }
    when Js_analyzer.no_side_effect_expression x ->
      zero_int_literal
  | ( { expression_desc = Number (Int { i = i0; _ }); _ },
      { expression_desc = Number (Int { i = i1; _ }); _ } ) ->
      int (Int32.mul i0 i1)
  | e, { expression_desc = Number (Int { i = i0; _ } | Uint i0); _ }
  | { expression_desc = Number (Int { i = i0; _ } | Uint i0); _ }, e ->
      let i = is_pos_pow i0 in
      if i >= 0 then int32_lsl e (small_int i)
      else
        call ?loc ?comment ~info:Js_call_info.builtin_runtime_call
          (dot (js_global "Math") L.imul)
          [ e1; e2 ]
  | _ ->
      call ?loc ?comment ~info:Js_call_info.builtin_runtime_call
        (dot (js_global "Math") L.imul)
        [ e1; e2 ]

let unchecked_int32_mul ?loc ?comment e1 e2 : J.expression =
  bin ?loc ?comment Mul e1 e2

let rec int32_bxor ?loc ?comment (e1 : t) (e2 : t) : J.expression =
  match (e1.expression_desc, e2.expression_desc) with
  | Number (Int { i = i1; _ }), Number (Int { i = i2; _ }) ->
      int ?comment (Int32.logxor i1 i2)
  | ( _,
      Bin
        {
          op = Lsr;
          expr1 = e2;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        } ) ->
      int32_bxor e1 e2
  | ( Bin
        {
          op = Lsr;
          expr1 = e1;
          expr2 = { expression_desc = Number (Int { i = 0l; _ } | Uint 0l); _ };
        },
      _ ) ->
      int32_bxor e1 e2
  | _ -> bin ?loc ?comment Bxor e1 e2

let rec int32_band ?loc ?comment (e1 : J.expression) (e2 : J.expression) :
    J.expression =
  match e1.expression_desc with
  | Bin
      {
        op = Bor;
        expr1 = a;
        expr2 = { expression_desc = Number (Int { i = 0l; _ }); _ };
      } ->
      (* Note that in JS
         {[ -1 >>> 0 & 0xffffffff = -1]} is the same as
         {[ (-1 >>> 0 | 0 ) & 0xffffff ]}
      *)
      int32_band a e2
  | _ -> bin ?loc ?comment Band e1 e2

(* let int32_bin ?loc ?comment op e1 e2 : J.expression =  *)
(*   make_expression ?loc ?comment (Int32_bin(op,e1, e2)) *)

(* TODO -- alpha conversion
    remember to add parens.. *)
let of_block ?loc ?comment ?e block : t =
  call ~info:Js_call_info.ml_full_call
    (fun_ ?loc ?comment ~method_:false ~return_unit:false []
       (match e with
       | None -> block
       | Some e ->
           List.append block [ { J.statement_desc = Return e; comment } ]))
    []

let is_null ?loc ?comment x = triple_equal ?loc ?comment x nil
let is_undefined ?loc ?comment x = triple_equal ?loc ?comment x undefined

let for_sure_js_null_undefined (x : t) =
  match x.expression_desc with Null | Undefined _ -> true | _ -> false

let is_null_undefined ?loc ?comment (x : t) : t =
  match x.expression_desc with
  | Null | Undefined _ -> true_
  | (Number _ | Array _ | Caml_block _) when no_side_effect x -> false_
  | _ -> make_expression ?loc ?comment (Is_null_or_undefined x)

let eq_null_undefined_boolean ?loc ?comment (a : t) (b : t) =
  match (a.expression_desc, b.expression_desc) with
  | ( (Null | Undefined _),
      ( Char_of_int _ | Char_to_int _ | Bool _ | Number _ | Typeof _ | Fun _
      | Array _ | Caml_block _ ) )
    when no_side_effect b ->
      false_
  | ( ( Char_of_int _ | Char_to_int _ | Bool _ | Number _ | Typeof _ | Fun _
      | Array _ | Caml_block _ ),
      (Null | Undefined _) )
    when no_side_effect a ->
      false_
  | Null, Undefined _ | Undefined _, Null -> false_
  | Null, Null | Undefined _, Undefined _ -> true_
  | _ -> bin ?loc ?comment EqEqEq a b

let neq_null_undefined_boolean ?loc ?comment (a : t) (b : t) =
  match (a.expression_desc, b.expression_desc) with
  | ( (Null | Undefined _),
      ( Char_of_int _ | Char_to_int _ | Bool _ | Number _ | Typeof _ | Fun _
      | Array _ | Caml_block _ ) )
    when no_side_effect b ->
      true_
  | ( ( Char_of_int _ | Char_to_int _ | Bool _ | Number _ | Typeof _ | Fun _
      | Array _ | Caml_block _ ),
      (Null | Undefined _) )
    when no_side_effect a ->
      true_
  | Null, Undefined _ | Undefined _, Null -> true_
  | Null, Null | Undefined _, Undefined _ -> false_
  | _ -> bin ?loc ?comment NotEqEq a b

(* TODO: in the future add a flag
   to set globalThis *)
let resolve_and_apply (s : string) (args : t list) : t =
  call ~info:Js_call_info.builtin_runtime_call
    (runtime_call ~module_name:Js_runtime_modules.external_polyfill
       ~fn_name:L.resolve
       [ str s ])
    args

let make_exception (s : string) =
  pure_runtime_call ~module_name:Js_runtime_modules.exceptions ~fn_name:L.create
    [ str s ]

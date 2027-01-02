(* Copyright (C) 2020- Hongbo Zhang, Authors of ReScript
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
module Flow_ast = Js_parser.Flow_ast

let function_arity params =
  (* Function.length excludes the first default parameter and all parameters
     after it. Defaults inside a destructuring pattern do not affect it. *)
  let rec count arity = function
    | []
    | (_, Flow_ast.Function.Param.RegularParam { default = Some _; _ }) :: _ ->
        arity
    | _ :: rest -> count (arity + 1) rest
  in
  count 0 params

let classify_exp ~has_comments =
  (* Unary minus can run user code or throw when it coerces an object. *)
  let rec is_primitive_literal = function
    | Flow_ast.Expression.StringLiteral _ | BooleanLiteral _ | NullLiteral _
    | NumberLiteral _ | BigIntLiteral _ ->
        true
    | Unary { operator = Minus; argument = _, arg; _ } ->
        is_primitive_literal arg
    | _ -> false
  in
  let rec is_obj_literal = function
    | Flow_ast.Expression.Identifier (_, { name = "undefined"; _ })
    | RegExpLiteral _ | ModuleRefLiteral _ ->
        true
    | Object { properties; _ } -> List.for_all ~f:is_literal_kv properties
    | Array { elements; _ } ->
        List.for_all
          ~f:(function
            | Flow_ast.Expression.Array.Expression (_, x) -> is_obj_literal x
            | _ -> false)
          elements
    | expr -> is_primitive_literal expr
  and is_literal_kv = function
    | Flow_ast.Expression.Object.Property
        ( _,
          Init
            {
              key =
                ( StringLiteral _ | NumberLiteral _ | BigIntLiteral _
                | Identifier _ );
              value = _, value;
              _;
            } ) ->
        is_obj_literal value
    | _ -> false
  in
  function
  | Flow_ast.Expression.Function
      {
        id = _;
        params = _, { params; _ };
        async = false;
        generator = false;
        predicate = None;
        _;
      } ->
      Js_raw_info.Js_function { arity = function_arity params; arrow = false }
  | ArrowFunction
      {
        id = None;
        params = _, { params; _ };
        async = false;
        generator = false;
        predicate = None;
        _;
      } ->
      Js_function { arity = function_arity params; arrow = true }
  | StringLiteral { comments; _ }
  | BooleanLiteral { comments; _ }
  | NullLiteral comments
  | NumberLiteral { comments; _ }
  | BigIntLiteral { comments; _ }
  | RegExpLiteral { comments; _ }
  | ModuleRefLiteral { comments; _ } ->
      let comment =
        match comments with
        | None -> None
        | Some { leading = [ (_, { kind = Block; text = comment; _ }) ]; _ } ->
            Some ("/*" ^ comment ^ "*/")
        | Some { leading = [ (_, { kind = Line; text = comment; _ }) ]; _ } ->
            Some ("//" ^ comment)
        | Some _ -> None
      in
      Js_literal { comment; has_comments }
  | Identifier (_, { name = "undefined"; _ }) ->
      Js_literal { comment = None; has_comments }
  | prog -> (
      match is_obj_literal prog with
      | true -> Js_literal { comment = None; has_comments }
      | false -> Js_exp_unknown)

(* It seems we do the parse twice
   - in parsing
   - in code generation *)
let classify ?(check_errors = Flow_ast_utils.Dont_check) ~loc str =
  let { Flow_ast_utils.prog; error; has_comments } =
    Flow_ast_utils.parse_expression ~loc ~check_errors str
  in
  match (check_errors, error) with
  | Check _, Some _ -> Js_raw_info.Js_exp_unknown
  | Check _, None | Dont_check, None -> classify_exp ~has_comments prog
  | Dont_check, Some _ -> Js_exp_unknown

let classify_stmt ~loc ~on_binding (prog : string) : Js_raw_info.stmt =
  let { Flow_ast_utils.prog; _ } =
    Flow_ast_utils.parse_program ~loc ~check_errors:Dont_check prog
  in
  match prog with
  | { statements = []; _ } -> Js_stmt_comment
  | { statements; _ } ->
      Js_raw_identifiers.iter_bindings statements ~f:on_binding;
      Js_stmt_unknown

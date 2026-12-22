(* Copyright (C) 2020 - Hongbo Zhang, Authors of ReScript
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
open Js_parser

let check_flow_errors ~loc ~content_loc ~delimiter source
    (errors : (Loc.t * Parse_error.t) list) =
  match errors with
  | [] -> None
  | ({ start; _end; _ }, first_error) :: _ ->
      Location.prerr_warning
        (Js_string_location.error_location ~loc ~content_loc ~delimiter source
           start _end)
        (Mel_ffi_warning (Parse_error.PP.error first_error));
      Some first_error

type check_errors =
  | Dont_check
  | Check of { delimiter : string option; content_loc : Location.t }

type 'a parse_result = {
  prog : 'a;
  error : Js_parser.Parse_error.t option;
  has_comments : bool;
}

let parse_generic : type a.
    loc:Location.t ->
    ?env:Parser_env.env ->
    parser:(Parser_env.env -> 'x * a) ->
    check_errors:check_errors ->
    string ->
    a parse_result =
 fun ~loc ?env ~parser ~check_errors str ->
  let env =
    match env with None -> Parser_env.init_env None str | Some env -> env
  in
  let (_, prog), errors = Parser_flow.do_parse env parser false in
  let has_comments = Parser_env.comments env <> [] in
  match check_errors with
  | Dont_check -> { prog; error = None; has_comments }
  | Check { delimiter; content_loc } ->
      let error = check_flow_errors ~loc ~content_loc ~delimiter str errors in
      { prog; error; has_comments }

let parse_expression =
  let with_eof parser env =
    (* Makes the input parser expect EOF at the end.
       Use this to error on trailing junk when parsing non-Program nodes. *)
    let ast = parser env in
    Parser_env.Expect.token env T_EOF;
    ast
  in
  let parse = with_eof Parser_flow.Parse.expression in
  fun ~loc ~check_errors str ->
    let env = Parser_env.init_env None str in
    match Parser_env.Peek.token env with
    | Token.T_EOF ->
        Location.raise_errorf ~loc
          "Invalid `%%raw' expression: empty expressions aren't supported"
    | _ -> parse_generic ~loc ~env ~parser:parse ~check_errors str

let parse_program ~loc ~check_errors str =
  let parser = Parser_flow.Parse.program in
  parse_generic ~loc ~parser ~check_errors str

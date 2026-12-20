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
  let space = " "
  let indent_str = "  "
  let newline = "\n"
end

let indent_cache = Array.init 33 ~f:(fun level -> String.make (level * 2) ' ')

type kind = File_descr of Unix.file_descr | Buffer of Buffer.t

type t = {
  kind : kind;
  mutable indent_level : int;
  mutable column : int;
  mutable line : int;
  mutable last_new_line : bool;
      (* only when we print newline, we print the indent *)
}

let output_string_len t s len =
  if len = 0 then ()
  else (
    (match t.kind with
    | File_descr fd -> Io.write fd s ~off:0 ~len
    | Buffer buf -> Buffer.add_string buf s);
    if len = 1 then
      match String.unsafe_get s 0 with
      | '\n' ->
          t.line <- t.line + 1;
          t.column <- 0
      | _ -> t.column <- t.column + 1
    else
      match String.index_opt s '\n' with
      | None -> t.column <- t.column + len
      | Some first_newline ->
          let line = ref (t.line + 1) in
          let column = ref 0 in
          for i = first_newline + 1 to len - 1 do
            match String.unsafe_get s i with
            | '\n' ->
                incr line;
                column := 0
            | _ -> incr column
          done;
          t.line <- !line;
          t.column <- !column)

let output_string t s = output_string_len t s (String.length s)

let output_string_no_newline_len t s len =
  if len = 0 then ()
  else (
    (match t.kind with
    | File_descr fd -> Io.write fd s ~off:0 ~len
    | Buffer buf -> Buffer.add_string buf s);
    t.column <- t.column + len)

let output_indent t =
  let level = t.indent_level in
  if level <= 0 then ()
  else if level < Array.length indent_cache then
    output_string t (Array.unsafe_get indent_cache level)
  else
    let chunk_level = Array.length indent_cache - 1 in
    let chunk = Array.unsafe_get indent_cache chunk_level in
    let rec loop level =
      if level >= chunk_level then (
        output_string t chunk;
        loop (level - chunk_level))
      else if level > 0 then
        output_string t (Array.unsafe_get indent_cache level)
    in
    loop level

let flush _t = ()

let from_fd fd =
  {
    kind = File_descr fd;
    line = 0;
    column = 0;
    indent_level = 0;
    last_new_line = false;
  }

let from_buffer buf =
  {
    kind = Buffer buf;
    line = 0;
    column = 0;
    indent_level = 0;
    last_new_line = false;
  }

let string t s =
  let len = String.length s in
  output_string_len t s len;
  t.last_new_line <- len > 0 && Stdlib.String.unsafe_get s (len - 1) = '\n'

let string_no_newline t s =
  let len = String.length s in
  output_string_no_newline_len t s len;
  if len > 0 then t.last_new_line <- false

let newline t =
  if not t.last_new_line then (
    output_string t L.newline;
    output_indent t;
    t.last_new_line <- true)

let at_least_two_lines t =
  if not t.last_new_line then output_string t L.newline;
  output_string t L.newline;
  output_indent t;
  t.last_new_line <- true

let force_newline t =
  output_string t L.newline;
  output_indent t;
  t.last_new_line <- true

let space t = output_string t L.space

let group t i action =
  if i = 0 then action ()
  else
    let old = t.indent_level in
    t.indent_level <- t.indent_level + i;
    Fun.protect ~finally:(fun () -> t.indent_level <- old) (fun () -> action ())

let vgroup = group

let paren t action =
  string t "(";
  let v = action () in
  string t ")";
  v

let bracket fmt u =
  string fmt "[";
  let v = u () in
  string fmt "]";
  v

let brace_vgroup st n action =
  string st "{";
  let v =
    vgroup st n (fun () ->
        newline st;
        let v = action () in
        v)
  in
  force_newline st;
  string st "}";
  v

let bracket_vgroup st n action =
  string st "[";
  let v =
    vgroup st n (fun () ->
        newline st;
        let v = action () in
        v)
  in
  force_newline st;
  string st "]";
  v

let bracket_group st n action = group st n (fun () -> bracket st action)

let paren_vgroup st n action =
  string st "(";
  let v =
    group st n (fun () ->
        newline st;
        let v = action () in
        v)
  in
  newline st;
  string st ")";
  v

let paren_group st n action = group st n (fun () -> paren st action)

let cond_paren_group st b action =
  if b then paren_group st 0 action else action ()

(* let indent t n =
   t.indent_level <- t.indent_level + n *)

let flush t () = flush t

module Scope = struct
  type entry = { stamps : int Int.Map.t; next : int }

  type t = {
    names : entry String.Map.t;
    raw_names : String.Set.t;
    globals : String.Set.t;
  }

  let empty =
    {
      names = String.Map.empty;
      raw_names = String.Set.empty;
      globals = String.Set.empty;
    }

  let reserve_raw t names =
    { t with raw_names = String.Set.union t.raw_names names }

  let add_ident ~generated ~mangled:name stamp cxt =
    let entry =
      match String.Map.find_opt name cxt.names with
      | Some entry -> entry
      | None -> { stamps = Int.Map.empty; next = 0 }
    in
    match Int.Map.find_opt stamp entry.stamps with
    | Some i -> (i, cxt)
    | None ->
        let rec available i =
          let candidate =
            if i = 0 then name else name ^ "$" ^ string_of_int i
          in
          if
            (i <> 0 && String.Map.mem candidate cxt.names)
            || (generated || i <> 0)
               && (String.Set.mem candidate cxt.raw_names
                  || String.Set.mem candidate cxt.globals)
          then available (i + 1)
          else i
        in
        let i = available entry.next in
        let entry =
          { stamps = Int.Map.add ~key:stamp ~data:i entry.stamps; next = i + 1 }
        in
        (i, { cxt with names = String.Map.add ~key:name ~data:entry cxt.names })

  (*
   same as {!Js_dump.ident} except it generates a string instead of doing the printing
   For fast/debug mode, we can generate the name as
       [Printf.sprintf "%s$%d" name id.stamp] which is
       not relevant to the context

   Attention:
   - $$Array.length, due to the fact that global module is
       always printed in the begining(via imports), so you get a gurantee,
       (global modules will not be printed as [List$1])

       However, this means we loose the ability of dynamic loading, is it a big
       deal? we can fix this by a scanning first, since we already know which
       modules are global

       check [test/test_global_print.ml] for regression
   - collision
      It is obvious that for the same identifier that they
      print the same name.

      It also needs to be hold that for two different identifiers,
      they print different names:
      - This happens when they escape to the same name and
        share the  same stamp
      So the key has to be mangled name  + stamp
      otherwise, if two identifier happens to have same mangled name,
      if we use the original name as key, they can have same id (like 0).
      then it caused a collision

      Here we can guarantee that if mangled name and stamp are not all the same
      they can not have a collision *)
  let str_of_ident (cxt : t) (id : Ident.t) : string * t =
    match Ident.Mangled.of_ident id with
    | Reserved name -> (name, cxt)
    | Mangled name ->
        let i, new_cxt =
          add_ident ~generated:(Ident.is_generated id) ~mangled:name
            (Ident.stamp id) cxt
        in
        ((if i == 0 then name else name ^ "$" ^ string_of_int i), new_cxt)

  let ident (cxt : t) f (id : Ident.t) : t =
    let str, cxt = str_of_ident cxt id in
    string f str;
    cxt

  let scope_name id =
    match Ident.Mangled.of_ident id with
    | Mangled name -> name
    | Reserved name -> (
        (* Dotted globals are printed verbatim. Reserve their root, which is
           the identifier a local binding could shadow. *)
        match String.index_opt name '.' with
        | None -> name
        | Some len -> String.sub name ~pos:0 ~len)

  (* An imported module and a JS global may both have stamp zero. Leave
     the stamp free for the module when reserving the global's name. *)
  let reserved = { stamps = Int.Map.empty; next = 1 }

  let reserve_root t id =
    let key = scope_name id in
    if String.Map.mem key t.names then t
    else { t with names = String.Map.add ~key ~data:reserved t.names }

  (* Bare externals may refer to a source binding, but never to a
     generated temporary or suffix. *)
  let reserve_global t id =
    let name = Ident.name id in
    if String.contains name '.' then reserve_root t id
    else { t with globals = String.Set.add name t.globals }

  let merge (cxt : t) (set : Ident.Set.t) =
    Ident.Set.fold set ~init:cxt ~f:(fun ident acc ->
        if Ident.is_js ident then reserve_root acc ident
        else
          snd
            (add_ident ~generated:(Ident.is_generated ident)
               ~mangled:(scope_name ident) (Ident.stamp ident) acc))

  (* Nested functions inherit raw names and only the globals they capture. *)
  let sub_scope (scope : t) (idents : Ident.Set.t) : t =
    Ident.Set.fold idents ~init:{ empty with raw_names = scope.raw_names }
      ~f:(fun id acc ->
        let mangled = scope_name id in
        match String.Map.find_opt mangled scope.names with
        | None -> assert false
        | Some entry ->
            if String.Map.mem mangled acc.names then acc
            else
              {
                acc with
                names = String.Map.add ~key:mangled ~data:entry acc.names;
              })
end

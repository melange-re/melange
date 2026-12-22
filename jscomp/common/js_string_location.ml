(* Copyright (C) 2026 Melange authors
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

(* Flow columns count Unicode code points, including supplementary characters
   as one column. Its line endings also include CR, U+2028 and U+2029. *)
let byte_offset source ({ line; column } : Js_parser.Loc.position) =
  let length = String.length source in
  let rec scan i l c =
    if i >= length || (l = line && c >= column) then i
    else
      let d = String.get_utf_8_uchar source i in
      let next = i + Uchar.utf_decode_length d in
      match Uchar.to_int (Uchar.utf_decode_uchar d) with
      | 0x0d when next < length && source.[next] = '\n' ->
          scan (next + 1) (l + 1) 0
      | 0x0d | 0x0a | 0x2028 | 0x2029 -> scan next (l + 1) 0
      | _ -> scan next l (c + 1)
  in
  scan 0 1 0

let position (start : Lexing.position) written offset =
  let pos_lnum = ref start.pos_lnum and pos_bol = ref start.pos_bol in
  for i = 0 to offset - 1 do
    (* OCaml counts LF, including CRLF, but not standalone CR or U+2028. *)
    if written.[i] = '\n' then (
      incr pos_lnum;
      pos_bol := start.pos_cnum + i + 1)
  done;
  {
    start with
    pos_cnum = start.pos_cnum + offset;
    pos_lnum = !pos_lnum;
    pos_bol = !pos_bol;
  }

let written_content (loc : Location.t) =
  let start = loc.loc_start.pos_cnum and stop = loc.loc_end.pos_cnum in
  let slice text base length =
    if start < base || stop < start || stop > base + length then None
    else Some (String.sub text ~pos:(start - base) ~len:(stop - start))
  in
  match !Location.input_lexbuf with
  | Some buf when buf.lex_curr_p.pos_fname = loc.loc_start.pos_fname ->
      slice (Bytes.to_string buf.lex_buffer) buf.lex_abs_pos buf.lex_buffer_len
  | _ -> (
      match Io.read_file loc.loc_start.pos_fname with
      | Ok text -> slice text 0 (String.length text)
      | Error _ -> None)

(* The lexer may shorten strings. Recover the two endpoints while decoding
   the original text, and use them only if it still matches the PPX payload. *)
let decoded_range ~delimiter written source start stop =
  let length = String.length written in
  let decoded = Buffer.create (String.length source) in
  let first = ref length and last = ref 0 in
  let newline i =
    if i < length && written.[i] = '\n' then Some (i + 1)
    else if i + 1 < length && written.[i] = '\r' && written.[i + 1] = '\n' then
      Some (i + 2)
    else None
  in
  let escape i =
    let char c =
      Buffer.add_char decoded c;
      i + 2
    in
    let number prefix pos len =
      let n = int_of_string (prefix ^ String.sub written ~pos ~len) in
      Buffer.add_char decoded (Char.chr n);
      pos + len
    in
    match written.[i + 1] with
    | 'n' -> char '\n'
    | 'r' -> char '\r'
    | 'b' -> char '\b'
    | 't' -> char '\t'
    | ('\\' | '"' | '\'' | ' ') as c -> char c
    | '0' .. '9' -> number "" (i + 1) 3
    | 'x' -> number "0x" (i + 2) 2
    | 'o' -> number "0o" (i + 2) 3
    | 'u' when i + 2 < length && written.[i + 2] = '{' ->
        let pos = i + 3 in
        let close = String.index_from written pos '}' in
        let n =
          int_of_string ("0x" ^ String.sub written ~pos ~len:(close - pos))
        in
        Buffer.add_utf_8_uchar decoded (Uchar.of_int n);
        close + 1
    | _ ->
        Buffer.add_char decoded '\\';
        i + 1
  in
  let rec scan i =
    if i < length then (
      let before = Buffer.length decoded in
      let next =
        match newline i with
        | Some next ->
            Buffer.add_char decoded '\n';
            next
        | None when delimiter = None && written.[i] = '\\' && i + 1 < length
          -> (
            match newline (i + 1) with
            | None -> escape i
            | Some next ->
                let j = ref next in
                while
                  !j < length && (written.[!j] = ' ' || written.[!j] = '\t')
                do
                  incr j
                done;
                !j)
        | None ->
            Buffer.add_char decoded written.[i];
            i + 1
      in
      let after = Buffer.length decoded in
      if before <= start && start < after then first := i;
      if before < stop && stop <= after then last := next;
      scan next)
  in
  try
    scan 0;
    if String.equal (Buffer.contents decoded) source then
      Some (!first, if start = stop then !first else !last)
    else None
  with Invalid_argument _ | Failure _ | Not_found -> None

let error_location ~(loc : Location.t) ~(content_loc : Location.t) ~delimiter
    source start stop =
  let start = byte_offset source start and stop = byte_offset source stop in
  let at written (start, stop) =
    let pos = position content_loc.loc_start written in
    { loc with loc_start = pos start; loc_end = pos stop }
  in
  let length = content_loc.loc_end.pos_cnum - content_loc.loc_start.pos_cnum in
  if content_loc.loc_ghost then loc
  else if length = String.length source then at source (start, stop)
  else
    match written_content content_loc with
    | None -> loc
    | Some written -> (
        match decoded_range ~delimiter written source start stop with
        | None -> loc
        | Some range -> at written range)

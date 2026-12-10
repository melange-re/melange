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
      match source.[i] with
      | '\r' when i + 1 < length && source.[i + 1] = '\n' ->
          scan (i + 2) (l + 1) 0
      | '\r' | '\n' -> scan (i + 1) (l + 1) 0
      | '\xe2'
        when i + 2 < length
             && source.[i + 1] = '\x80'
             && (source.[i + 2] = '\xa8' || source.[i + 2] = '\xa9') ->
          scan (i + 3) (l + 1) 0
      | _ ->
          let j = ref (i + 1) in
          while !j < length && Char.code source.[!j] land 0xc0 = 0x80 do
            incr j
          done;
          scan !j l (c + 1)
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

(* Reconstruct source offsets only when the lexer shortened a string. Check
   the decoded contents before using a file: a PPX can change the payload or
   supply a location whose original source is unavailable. *)
let decoded_offsets ~delimiter written source =
  let length = String.length written in
  let offsets = Array.make (String.length source + 1) 0 in
  let decoded = Buffer.create length in
  let emit start stop value =
    let at = Buffer.length decoded in
    Buffer.add_string decoded value;
    if Buffer.length decoded > String.length source then raise Exit;
    for i = at to Buffer.length decoded - 1 do
      offsets.(i) <- start
    done;
    offsets.(Buffer.length decoded) <- stop
  in
  let newline i =
    if i < length && written.[i] = '\n' then Some (i + 1)
    else if i + 1 < length && written.[i] = '\r' && written.[i + 1] = '\n'
    then Some (i + 2)
    else None
  in
  let rec scan i =
    if i < length then
      match newline i with
      | Some stop ->
          emit i stop "\n";
          scan stop
      | None when delimiter = None && written.[i] = '\\' && i + 1 < length ->
          let stop, value =
            match newline (i + 1) with
            | Some stop ->
                let j = ref stop in
                while
                  !j < length && (written.[!j] = ' ' || written.[!j] = '\t')
                do
                  incr j
                done;
                (!j, "")
            | None -> (
                let char stop c = (stop, String.make 1 c) in
                let number prefix start digits stop =
                  char stop
                    (Char.chr
                       (int_of_string
                          (prefix ^ String.sub written ~pos:start ~len:digits)))
                in
                match written.[i + 1] with
                | 'n' -> char (i + 2) '\n'
                | 'r' -> char (i + 2) '\r'
                | 'b' -> char (i + 2) '\b'
                | 't' -> char (i + 2) '\t'
                | ('\\' | '"' | '\'' | ' ') as c -> char (i + 2) c
                | '0' .. '9' -> number "" (i + 1) 3 (i + 4)
                | 'x' -> number "0x" (i + 2) 2 (i + 4)
                | 'o' -> number "0o" (i + 2) 3 (i + 5)
                | 'u' when i + 2 < length && written.[i + 2] = '{' ->
                    let stop = String.index_from written (i + 3) '}' in
                    let code =
                      int_of_string
                        ("0x"
                        ^ String.sub written ~pos:(i + 3) ~len:(stop - i - 3))
                    in
                    let buf = Buffer.create 4 in
                    Buffer.add_utf_8_uchar buf (Uchar.of_int code);
                    (stop + 1, Buffer.contents buf)
                | _ -> (i + 2, String.sub written ~pos:i ~len:2))
          in
          emit i stop value;
          scan stop
      | None ->
          emit i (i + 1) (String.make 1 written.[i]);
          scan (i + 1)
  in
  try
    scan 0;
    if String.equal (Buffer.contents decoded) source then Some offsets else None
  with Exit | Invalid_argument _ | Failure _ | Not_found -> None

let error_location ~(loc : Location.t) ~(content_loc : Location.t) ~delimiter
    source start stop =
  let length = content_loc.loc_end.pos_cnum - content_loc.loc_start.pos_cnum in
  let written =
    if (not content_loc.loc_ghost) && length = String.length source then
      Some (source, Fun.id)
    else
      Option.bind (written_content content_loc) ~f:(fun written ->
          Option.map (decoded_offsets ~delimiter written source)
            ~f:(fun offsets -> (written, fun i -> offsets.(i))))
  in
  match written with
  | None -> loc
  | Some (written, offset) ->
      let pos p =
        position content_loc.loc_start written (offset (byte_offset source p))
      in
      { loc with loc_start = pos start; loc_end = pos stop }

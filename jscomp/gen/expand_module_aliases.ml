(**************************************************************************)
(*                                                                        *)
(*                                 OCaml                                  *)
(*                                                                        *)
(*                 Jeremie Dimino, Jane Street Europe                     *)
(*                                                                        *)
(*   Copyright 2017 Jane Street Group LLC                                 *)
(*                                                                        *)
(*   All rights reserved.  This file is distributed under the terms of    *)
(*   the GNU Lesser General Public License version 2.1, with the          *)
(*   special exception on linking described in the file LICENSE.          *)
(*                                                                        *)
(**************************************************************************)

let expand_line prefix in_aliases line =
  let line =
    Option.value ~default:line (String.drop_suffix ~suffix:"\r" line)
  in
  match String.trim line with
  | "(*MODULE_ALIASES*)" -> true
  | s
    when in_aliases
         && (String.starts_with ~prefix:"module " s
            || String.starts_with ~prefix:"module\t" s) ->
      Scanf.sscanf s "module %s = %s" (fun name target ->
          Printf.printf "\n(** @canonical %s.%s *)\nmodule %s = %s__%s\n" prefix
            name name prefix target);
      true
  | _ ->
      print_endline line;
      in_aliases

let () =
  let prefix = Sys.argv.(1) and filename = Sys.argv.(2) in
  Printf.printf "# 1 %S\n" filename;
  In_channel.with_open_text filename (fun ic ->
      ignore (In_channel.fold_lines (expand_line prefix) false ic))

(* The MIT License

  Copyright (c) 2016 Jane Street Group, LLC <opensource@janestreet.com>

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE.
*)

(* Read *)
val with_file_in_fd : string -> f:(Unix.file_descr -> 'a) -> 'a

val read_up_to : Unix.file_descr -> len:int -> string
(** Read [len] bytes, returning a shorter string only at end of file. *)

val read_file_exn : ?binary:bool -> string -> string
val read_file : ?binary:bool -> string -> (string, exn) result

(* Write *)
val with_file_out_fd : ?perm:int -> string -> f:(Unix.file_descr -> 'a) -> 'a
val write : Unix.file_descr -> string -> off:int -> len:int -> unit
val write_file_exn : ?binary:bool -> ?perm:int -> string -> string -> unit

val write_file :
  ?binary:bool -> ?perm:int -> string -> string -> (unit, exn) result

val write_filev_exn : ?binary:bool -> ?perm:int -> string -> string list -> unit

val write_filev :
  ?binary:bool -> ?perm:int -> string -> string list -> (unit, exn) result

(** Dependency-light framing checks for the JavaScript backend's CMJ files.
    The actual backend supplies [decode], typed against its real CMJ record.
    This module deliberately knows nothing about the Marshal layout: it checks
    the byte bound and digest, and passes the decoded body to that one reader. *)

type decoder = source:string -> body:string -> string array

exception Error of string

let max_bytes = 64 * 1024 * 1024
let marshal_header_size = 16

let of_string ~decode ~source contents =
  let fail message = raise (Error (source ^ ": " ^ message)) in
  let length = String.length contents in
  if length < marshal_header_size || length > max_bytes then
    fail "CMJ metadata is outside the private byte bound";
  let body = String.sub contents marshal_header_size (length - marshal_header_size) in
  let expected = String.sub contents 0 marshal_header_size in
  if not (Digest.equal expected (Digest.string body)) then
    fail "CMJ metadata digest mismatch";
  try decode ~source ~body
  with Failure message | Invalid_argument message ->
    fail ("invalid CMJ Marshal metadata: " ^ message)

let read_file ~decode path =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr channel) (fun () ->
    let length = in_channel_length channel in
    if length < marshal_header_size || length > max_bytes then
      raise (Error (path ^ ": CMJ metadata is outside the private byte bound"));
    of_string ~decode ~source:path (really_input_string channel length))

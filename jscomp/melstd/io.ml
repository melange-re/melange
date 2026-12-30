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

let protectx x ~f ~finally =
  match f x with
  | y ->
      finally x;
      y
  | exception exn ->
      let backtrace = Printexc.get_raw_backtrace () in
      (match finally x with () | (exception _) -> ());
      Printexc.raise_with_backtrace exn backtrace

let with_file_in ?(binary = true) fn ~f =
  protectx
    (if binary then Stdlib.open_in_bin fn else Stdlib.open_in fn)
    ~finally:close_in ~f

let rec openfile fn flags perm =
  match Unix.openfile fn flags perm with
  | fd -> fd
  | exception Unix.Unix_error (EINTR, _, _) -> openfile fn flags perm

let with_file_in_fd fn ~f =
  protectx (openfile fn [ O_RDONLY; O_CLOEXEC ] 0) ~f ~finally:Unix.close

let rec unix_read fd buf pos len =
  match Unix.read fd buf pos len with
  | bytes_read -> bytes_read
  | exception Unix.Unix_error (EINTR, _, _) -> unix_read fd buf pos len

let read_up_to fd ~len =
  let buf = Bytes.create len in
  let rec loop pos =
    if pos = len then Bytes.unsafe_to_string buf
    else
      match unix_read fd buf pos (len - pos) with
      | 0 -> Bytes.sub_string buf ~pos:0 ~len:pos
      | n -> loop (pos + n)
  in
  loop 0

let read_file_exn =
  (* We use 65536 because that is the size of OCaml's IO buffers. *)
  let chunk_size = 65536 in
  let file_too_big () =
    failwith "read_file: file is larger than Sys.max_string_length"
  in
  let read_all_unless_large =
    let rec eagerly_input_acc ic s ~pos ~len acc =
      if len <= 0 then acc
      else
        match input ic s pos len with
        | 0 -> acc
        | r -> eagerly_input_acc ic s ~pos:(pos + r) ~len:(len - r) (acc + r)
    in
    let eagerly_input_string ic len =
      let buf = Bytes.create len in
      let r = eagerly_input_acc ic buf ~pos:0 ~len 0 in
      if Int.equal r len then Bytes.unsafe_to_string buf
      else Bytes.sub_string buf ~pos:0 ~len:r
    in
    (* Generic function for channels such that seeking is unsupported or
       broken *)
    let read_all_generic t buffer =
      let rec loop () =
        Buffer.add_channel buffer t chunk_size;
        loop ()
      in
      try loop () with End_of_file -> Ok (Buffer.contents buffer)
    in
    fun t ->
      (* Optimisation for regular files: if the channel supports seeking, we
         compute the length of the file so that we read exactly what we need and
         avoid an extra memory copy. We expect that most files Dune reads are
         regular files so this optimizations seems worth it. *)
      match in_channel_length t with
      | exception Sys_error _ -> read_all_generic t (Buffer.create chunk_size)
      | n when n > Sys.max_string_length -> Error ()
      | n -> (
          (* For some files [in_channel_length] returns an invalid value. For
           instance for files in /proc it returns [0] and on Windows the
           returned value is larger than expected (it counts linebreaks as 2
           chars, even in text mode).

           To be robust in both directions, we: - use [eagerly_input_string]
           instead of [really_input_string] in case we reach the end of the file
           early - read one more character to make sure we did indeed reach the
           end of the file *)
          let s = eagerly_input_string t n in
          match input_char t with
          | exception End_of_file -> Ok s
          | c ->
              (* The [+ chunk_size] is to make sure there is at least [chunk_size]
              free space so that the first [Buffer.add_channel buffer t
             chunk_size] in [read_all_generic] does not grow the buffer. *)
              let buffer = Buffer.create (String.length s + 1 + chunk_size) in
              Buffer.add_string buffer s;
              Buffer.add_char buffer c;
              read_all_generic t buffer)
  in
  let read_file_chan ?binary fn =
    with_file_in fn ?binary ~f:(fun channel ->
        match read_all_unless_large channel with
        | Ok contents -> contents
        | Error () -> file_too_big ())
  in
  let read_all_fd =
    let rec fstat fd =
      match Unix.fstat fd with
      | stats -> stats
      | exception Unix.Unix_error (EINTR, _, _) -> fstat fd
    in
    let read_to_eof fd initial =
      let probe = Bytes.create 1 in
      match unix_read fd probe 0 1 with
      | 0 -> initial
      | _ ->
          let initial_length = String.length initial in
          if initial_length >= Sys.max_string_length then file_too_big ()
          else
            let capacity =
              if initial_length > Sys.max_string_length - chunk_size - 1 then
                Sys.max_string_length
              else initial_length + chunk_size + 1
            in
            let buffer = Buffer.create capacity in
            Buffer.add_string buffer initial;
            Buffer.add_char buffer (Bytes.get probe 0);
            let chunk = Bytes.create chunk_size in
            let rec loop () =
              match unix_read fd chunk 0 chunk_size with
              | 0 -> Buffer.contents buffer
              | n ->
                  if n > Sys.max_string_length - Buffer.length buffer then
                    file_too_big ()
                  else (
                    Buffer.add_subbytes buffer chunk 0 n;
                    loop ())
            in
            loop ()
    in
    fun fd ->
      let { Unix.st_size; _ } = fstat fd in
      if st_size > Sys.max_string_length then file_too_big ()
      else
        let initial = read_up_to fd ~len:st_size in
        if String.length initial < st_size then initial
        else read_to_eof fd initial
  in
  match Sys.backend_type with
  | Other _ ->
      (* use slow path for JSOO *)
      fun ?(binary = true) fn -> read_file_chan ~binary fn
  | Native | Bytecode ->
      fun ?(binary = true) fn ->
        if binary then with_file_in_fd fn ~f:read_all_fd
        else read_file_chan ~binary fn

let read_file ?binary fn =
  match read_file_exn ?binary fn with
  | contents -> Ok contents
  | exception exn -> Error exn

let default_out_perm = 0o666

let open_out ?(binary = true) ?(perm = default_out_perm) fn =
  let flags : Stdlib.open_flag list =
    [
      Open_wronly;
      Open_creat;
      Open_trunc;
      (if binary then Open_binary else Open_text);
    ]
  in
  Stdlib.open_out_gen flags perm fn

let with_file_out ?binary ?perm p ~f =
  protectx (open_out ?binary ?perm p) ~finally:close_out ~f

let with_file_out_fd ?(perm = default_out_perm) fn ~f =
  protectx
    (openfile fn [ O_WRONLY; O_CLOEXEC; O_CREAT; O_TRUNC ] perm)
    ~finally:Unix.close ~f

let rec write fd str ~off ~len =
  if len > 0 then
    match Unix.single_write_substring fd str off len with
    | exception Unix.Unix_error (EINTR, _, _) -> write fd str ~off ~len
    | 0 -> raise (Unix.Unix_error (EIO, "single_write", ""))
    | written -> write fd str ~off:(off + written) ~len:(len - written)

let write_file_exn =
  let write_file_fast ?(perm = default_out_perm) fn data =
    with_file_out_fd ~perm fn ~f:(fun fd ->
        write fd data ~off:0 ~len:(String.length data))
  in
  fun ?(binary = true) ?perm fn data ->
    if binary then write_file_fast ?perm fn data
    else with_file_out ~binary ?perm fn ~f:(fun oc -> output_string oc data)

let write_file ?binary ?perm fn data =
  match write_file_exn ?binary ?perm fn data with
  | () -> Ok ()
  | exception exn -> Error exn

let write_filev_exn =
  let write_filev_fast ?(perm = default_out_perm) fn data =
    with_file_out_fd ~perm fn ~f:(fun fd ->
        List.iter
          ~f:(fun chunk -> write fd chunk ~off:0 ~len:(String.length chunk))
          data)
  in
  fun ?(binary = true) ?perm fn data ->
    if binary then write_filev_fast ?perm fn data
    else
      with_file_out ~binary ?perm fn ~f:(fun oc ->
          List.iter ~f:(output_string oc) data)

let write_filev ?binary ?perm fn data =
  match write_filev_exn ?binary ?perm fn data with
  | () -> Ok ()
  | exception exn -> Error exn

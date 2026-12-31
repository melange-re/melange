exception E of int

let x = ref 1
let y = ref 2
let rec cycle = 0 :: cycle
let cycle_tail = match cycle with _ :: tail -> tail | [] -> []
let make_ref (n : int) : int ref = ref n
let add n = x := !x + n; !x
let f n = n + !y
let raise_shared (n : int) : int = raise (E n)
let use_cycle () = match cycle with head :: tail -> head + (match tail with _ :: _ -> 1 | [] -> 0) | [] -> 0

let saved_payload = ref []
let same_rethrow () =
  try
    (try raise_shared 11 with exn ->
      saved_payload := exn :: !saved_payload;
      raise exn)
  with exn ->
    (match exn, !saved_payload with
    | E payload, original :: _ when original == exn -> payload
    | _ -> 0)


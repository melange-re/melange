exception E of int
let raise_one () : int = raise (E 1)
let observed =
  try
    (try raise_one () with exn -> raise exn)
  with E value -> value

let saved_payload = ref []
let same_rethrow () =
  try
    (try raise_one () with exn ->
      saved_payload := exn :: !saved_payload;
      raise exn)
  with exn ->
    (match exn, !saved_payload with
    | E payload, original :: _ when original == exn -> payload
    | _ -> 0)

let rethrow_result = same_rethrow ()

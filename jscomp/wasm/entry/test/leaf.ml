exception E = Bridge.E

let forwarded =
  try Bridge.rethrow_shared 23 with exn ->
    (match exn, !Bridge.saved_payload with
    | Bridge.E payload, original :: _ when original == exn -> payload
    | _ -> 0)

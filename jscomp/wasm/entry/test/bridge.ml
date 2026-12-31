exception E = Z.E

let saved_payload : exn list ref = ref []

let rethrow_shared (n : int) : int =
  saved_payload := [];
  try Z.raise_shared n with exn ->
    saved_payload := exn :: !saved_payload;
    raise exn

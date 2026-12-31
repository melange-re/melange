exception Function_exn of int

let const_fn () = 40
let unary x = x + 1
let binary x y = (x * 100) + y
let binary_alias = binary
let f16 a01 a02 a03 a04 a05 a06 a07 a08 a09 a10 a11 a12 a13 a14 a15 a16 =
  a01 + a02 + a03 + a04 + a05 + a06 + a07 + a08 + a09 + a10 + a11 + a12 + a13 + a14 + a15 + a16

let tuple_functions = (unary, binary)
type binary_record = { call : int -> int -> int }
let record_function = { call = binary }
let function_list = [unary; unary]

let shared_nested = Z_function_helpers.nested 10
let shared_nested_alias = shared_nested

let make_recursive = Z_function_helpers.make_recursive
let make_mutual = Z_function_helpers.make_mutual

let nested = Z_function_helpers.nested
let make_nested = nested

let rethrow_shared () =
  let saved = ref [] in
  try
    (try raise (Function_exn 11) with exn ->
      saved := exn :: !saved;
      raise exn)
  with exn ->
    (match exn, !saved with
    | Function_exn payload, original :: _ when original == exn -> payload
    | _ -> 0)

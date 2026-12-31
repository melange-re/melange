(* More than 16 real source exports: the checked per-unit closure metadata is
   not restricted by the composed root aggregate's bounded module block. *)
let nested start =
  let cell = ref start in
  fun step ->
    cell := !cell + step;
    fun next -> cell := !cell + next; !cell

let make_recursive start =
  let cell = ref start in
  let rec loop n =
    if n = 0 then !cell
    else begin cell := !cell + 1; loop (n - 1) end
  in loop

let make_mutual start =
  let cell = ref start in
  let rec even n =
    if n = 0 then !cell
    else begin cell := !cell + 1; odd (n - 1) end
  and odd n =
    if n = 0 then !cell + 100
    else begin cell := !cell + 10; even (n - 1) end
  in (even, odd)

let multilevel a = fun b -> fun c -> a + b + c
let multilevel_pending = multilevel 3 5
let multilevel_pending_alias = multilevel_pending
let multilevel_result = multilevel_pending_alias 7

let isolated_stage = nested 20
let isolated_stage_pending = isolated_stage 1
let isolated_stage_pending_alias = isolated_stage_pending
let isolated_stage_result = isolated_stage_pending_alias 2
let const_value = 7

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

let shared_nested = nested 10
let shared_nested_alias = shared_nested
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

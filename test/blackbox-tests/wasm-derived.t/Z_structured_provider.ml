(* This bounded pair stays within the private 16-field root representation.
   The separate 25-export fixture tests the explicit >16 root rejection. *)
let unary x = x + 1
let binary x y = (x * 100) + y
let nested start =
  let cell = ref start in
  fun step ->
    cell := !cell + step;
    fun next -> cell := !cell + next; !cell

let tuple_functions = (unary, binary)
type binary_record = { call : int -> int -> int }
let record_function = { call = binary }
let function_list = [binary; binary]
let shared_nested = nested 10
let shared_nested_alias = shared_nested
let tuple_binary_identity = (snd tuple_functions) == binary
let tuple_pending = (snd tuple_functions) 3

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

let rec activation_nested = let offset = 1 in fun x -> fun y -> x + y + offset
let activation_alias = activation_nested

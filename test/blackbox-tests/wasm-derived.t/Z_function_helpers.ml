(* A separate real-source closure producer: calls here create and mutate ref
   cells, including recursive/mutually-recursive local capture environments. *)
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

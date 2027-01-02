let ordinary first second third = first + second + third
let direct = ordinary 1 2 3
let curried x = fun y z -> if x + y + z = 6 then fun q -> q else fun q -> q
let overapplied = curried 1 2 3 4
let late_result n = curried 1 2 3 n
let returned : int -> int = curried 10 11 12
let labelled ~first ~second third = first + second + third
let label_forward = labelled ~first:1 ~second:2 3
let label_reverse = labelled ~second:2 ~first:1 5

let label_default_free_stage =
  let suspended = labelled ~second:6 in
  suspended ~first:4 5

let rec recurse n = if n = 0 then 0 else if n = 1 then 1 else 1 + recurse (n - 1)

let mutable_capture first second =
  let counter = ref (first + second) in
  fun next ->
    counter := !counter + next;
    !counter

let saved_capture = mutable_capture 1 2
let capture_first = saved_capture 3
let capture_second = saved_capture 4
let write_mutable (cell : int ref) = cell := 17

let return_closure first =
  let captured = ref first in
  fun next ->
    captured := !captured + next;
    !captured

let zero () = 17
let staged = curried 1 2 3
let identity = staged 4

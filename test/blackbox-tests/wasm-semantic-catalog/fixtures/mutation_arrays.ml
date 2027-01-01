type cell = { mutable value : int; stamp : int }

let order = ref []
let mark n = order := n :: !order; n
let cell = { value = 1; stamp = 9 }
let alias = cell
let array = [| 1; 2; 3 |]
let array_alias = array
let computed_index = ref 0
let next_index () = let n = !computed_index in computed_index := n + 1; n

let () =
  cell.value <- mark 4 + mark 5;
  array.(next_index ()) <- mark 10 + mark 20;
  array_alias.(1) <- cell.value;
  alias.value <- alias.value + array.(1)

let snapshot = [| cell.value; cell.stamp; array.(0); array.(1); array.(2); !computed_index; List.length !order |]
let immutable_array_copy = Array.copy array
let () = immutable_array_copy.(0) <- 99
let trace =
  [| snapshot; immutable_array_copy; array;
     if array == array_alias then [| 1 |] else [| 0 |];
     if immutable_array_copy == array then [| 1 |] else [| 0 |] |]

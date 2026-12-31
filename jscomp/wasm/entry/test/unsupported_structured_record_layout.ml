type original = { x : int -> int; y : int -> int -> int }
type reordered = { y : int -> int -> int; x : int -> int }
let original_value : original = { x = (fun x -> x + 1); y = (fun x y -> (x * 100) + y) }
let cast : reordered = Obj.magic original_value
let observed = cast.x 3

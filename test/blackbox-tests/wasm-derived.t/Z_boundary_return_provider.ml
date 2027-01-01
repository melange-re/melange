exception Boundary_marker of int

type flat = { mutable x : int; mutable y : int }
let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let leak () : int array = Obj.magic pair
let leak_ref () : int ref = Obj.magic pair
let leak_array () : int array = Obj.magic pair
let leak_record () : flat = Obj.magic pair

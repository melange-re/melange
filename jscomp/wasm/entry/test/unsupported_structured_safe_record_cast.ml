type flat = { mutable x : int; mutable y : int }
let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let alias : flat = Obj.magic pair
let () = alias.y <- 0
let after = (snd pair) 3 4

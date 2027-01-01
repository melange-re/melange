type flat = { mutable x : int; mutable y : int }
let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let corrupt (alias : flat) = alias.y <- 0
let before = (snd pair) 3 4
let () = corrupt (Obj.magic pair)
let after = (snd pair) 3 4

type flat = { mutable x : int; mutable y : int }
let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let identity (alias : flat) = alias
let alias_after = identity (Obj.magic pair)
let before = (snd pair) 3 4
let corrupt = alias_after.y <- 0
let after = (snd pair) 3 4

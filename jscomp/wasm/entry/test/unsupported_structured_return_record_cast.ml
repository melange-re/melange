type flat = { mutable x : int; mutable y : int }
let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let return_alias () : flat = Obj.magic pair
let before = (snd pair) 3 4
let returned = return_alias ()
let corrupt = returned.y <- 0
let after = (snd pair) 3 4

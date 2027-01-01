let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let return_alias () : int array = Obj.magic pair
let alias_after = return_alias ()
let before = (snd pair) 3 4
let corrupt = alias_after.(1) <- 0
let after = (snd pair) 3 4

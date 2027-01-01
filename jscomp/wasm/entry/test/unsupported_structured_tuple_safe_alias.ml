let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let before = (snd pair) 3 4
let safe_alias : int array = Obj.magic pair
let corrupt = safe_alias.(1) <- 0
let after = (snd pair) 3 4

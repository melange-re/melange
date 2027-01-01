let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let corrupt (alias : int array) = alias.(1) <- 0
let before = (snd pair) 3 4
let () = corrupt (Obj.magic pair)
let after = (snd pair) 3 4

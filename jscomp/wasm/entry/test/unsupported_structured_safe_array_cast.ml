let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let alias : int array = Obj.magic pair
let () = alias.(1) <- 0
let after = (snd pair) 3 4

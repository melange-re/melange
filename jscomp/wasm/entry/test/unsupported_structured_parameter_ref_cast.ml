let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let corrupt (alias : int ref) = alias := 0
let before = (fst pair) 3
let () = corrupt (Obj.magic pair)
let after = (fst pair) 3

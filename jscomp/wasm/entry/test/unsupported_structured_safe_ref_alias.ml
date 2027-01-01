let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let before = (fst pair) 3
let safe_alias : int ref = Obj.magic pair
let corrupt = safe_alias := 0
let after = (fst pair) 3

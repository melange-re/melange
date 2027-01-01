let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let before = (snd pair) 3 4
let () = Z_boundary_provider.corrupt (Obj.magic pair)
let after = (snd pair) 3 4

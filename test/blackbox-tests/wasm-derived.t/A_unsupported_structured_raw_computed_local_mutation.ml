let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let raw = Obj.repr pair
let alias = raw
let before = (snd pair) 3 4
let corrupt = (Obj.magic alias : Obj.t array).(1) <- Obj.repr (ref 0)
let after = (snd pair) 3 4

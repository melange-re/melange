let pair : (int -> int) * (int -> int) = ((fun x -> x + 1), fun x -> x + 2)
let before = (snd pair) 3
let corrupt = (Obj.magic pair : Obj.t array).(1) <- Obj.repr (ref 0)
let after = (snd pair) 3

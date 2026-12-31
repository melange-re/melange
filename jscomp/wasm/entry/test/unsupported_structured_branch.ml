(* A supported first alternative cannot conceal an opaque second alternative. *)
let pair flag : (int -> int) * (int -> int) =
  if flag then ((fun x -> x + 1), fun x -> x + 2)
  else ((fun x -> x + 1), Obj.magic (ref 0))
let observed = (snd (pair false)) 3

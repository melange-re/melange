(* A CMI/container arrow cannot make an opaque field callable. *)
let pair : (int -> int) * (int -> int) =
  ((fun x -> x + 1), Obj.magic (ref 0))
let observed = (snd pair) 3

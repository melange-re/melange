(* This valid JS unit must not manufacture a callable CMW field. *)
let pair : (int -> int) * (int -> int) =
  ((fun x -> x + 1), Obj.magic (ref 0))

(* A residual CMI arrow is not evidence that a mutable projection is callable. *)
let opaque_result (source : (int -> int) ref) () : int -> int = !source
let observed = opaque_result (ref (fun n -> n)) () 3

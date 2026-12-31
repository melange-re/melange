(* [%identity] erases this coercion, leaving a projection of a mutable block.
   Its CMI arrow is not proof that the projected word is a callable closure. *)
let contents = ref 0
let opaque_function : int -> int = Obj.magic !contents
let apply_opaque () = opaque_function 1

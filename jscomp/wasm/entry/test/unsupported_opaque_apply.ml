(* An arbitrary block forged through Obj.magic is not closure provenance. *)
let opaque_function : int -> int = Obj.magic (ref 0)
let apply_opaque () = opaque_function 1

(* Check the application result after its argument substitutions. *)
let opaque_result () : int -> int = (fun value -> Obj.magic value) 0
let observed = opaque_result () 3

(* An unknown computed projection cannot be promoted to a closure solely by
   the CMI annotation on its destination binding. *)
let values = [| 0 |]
let opaque_function : int -> int = Obj.magic values.(0)
let apply_opaque () = opaque_function 1

(* A float-record projection is not closure provenance.  In particular, an
   expected CMI arrow must not turn its opaque runtime word into a callable. *)
let cell = { contents = 1.0 }
let opaque_function : int -> int = Obj.magic cell.contents
let apply_opaque () = opaque_function 1

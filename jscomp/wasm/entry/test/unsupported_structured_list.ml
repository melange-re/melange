(* Every list element with an arrow type needs actual callable provenance. *)
let functions : (int -> int) list = [ (fun x -> x + 1); Obj.magic (ref 0) ]
let observed = match functions with [ _; call ] -> call 3 | _ -> 0

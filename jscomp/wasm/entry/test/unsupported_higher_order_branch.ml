(* The non-function argument remains non-callable after typed branch joining. *)
let compare (callback : int -> int) value = callback value
let branch flag value = (if flag then (fun (n : int) -> n) else value : int -> int)
let observed = compare (branch true (Obj.magic 0)) 0

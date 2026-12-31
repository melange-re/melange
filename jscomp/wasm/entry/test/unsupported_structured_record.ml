(* A record's expected field type is not callable provenance. *)
type boxed = { call : int -> int }
let record = { call = Obj.magic (ref 0) }
let observed = record.call 3

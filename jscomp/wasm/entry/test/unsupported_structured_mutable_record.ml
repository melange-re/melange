type boxed = { mutable call : int -> int }
let record = { call = fun x -> x + 1 }
let corrupt () = record.call <- Obj.magic (ref 0)
let observed () = record.call 3

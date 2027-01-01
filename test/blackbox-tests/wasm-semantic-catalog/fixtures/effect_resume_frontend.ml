external resume : ('a, 'b) Effect.Deep.continuation -> 'a -> 'b = "%resume"
let unreachable () = ()
let trace = [| unreachable () |]

external reperform : 'a Effect.t -> ('a, 'b) Effect.Deep.continuation -> 'b = "%reperform"
let unreachable () = ()
let trace = [| unreachable () |]

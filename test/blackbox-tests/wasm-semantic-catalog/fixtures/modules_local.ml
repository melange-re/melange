module Counter = struct
  let initial = 40
  let next n = n + 1
end

let local =
  let module Add = struct let apply a b = a + b end in
  Add.apply Counter.initial (Counter.next 1)

module type Counter_sig = sig val initial : int val next : int -> int end

let first_class () =
  let module M = (val (module Counter : Counter_sig)) in
  M.next M.initial

let trace = [| local; first_class (); Counter.next Counter.initial |]

let events = ref []
let record n = let previous = !events in events := n :: previous; n
let pair a b = a * 100 + b
let call0 () = record 3
let call1 a = a + record 4
let call2 a b = a + b + record 5
let direct = pair (record 1) (record 2)
let nested = call1 (call2 (record 6) (record 7))
let conditional = if record 8 = 8 then record 9 else record 10
let logical = (record 11 = 0) && (record 12 = 12)
let trace =
  (direct, nested, conditional, (if logical then 1 else 0),
   call0 (), call1 10, call2 10 20, Array.of_list (List.rev !events))

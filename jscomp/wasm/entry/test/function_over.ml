let body n = n + 1000000

let over a = fun b -> fun c -> fun d -> (a * 1000000) + (b * 10000) + (c * 100) + d
let over_one = let pending = over 1 2 in pending 3 4
let over_two = let pending = over 1 2 3 in pending 4
let over_three = (((over 1) 2) 3) 4
let over_result_alias =
  let pending = over 1 in
  let alias = pending in
  if pending == alias then pending 2 3 4 else 0

(* Total arity two, followed by another arrow. Every additional one-argument
   application returns a new known continuation, never a 16+1 batch. *)
let over_arity2 x y = fun z -> fun w -> body (x + y + z + w)
let over_arity2_pending = over_arity2 1 2 3
let over_arity2_alias = over_arity2_pending
let over_arity2_alias_identity = over_arity2_pending == over_arity2_alias
let over_arity2_result = over_arity2_pending 4
let over_arity2_more = over_arity2 1 2 3 4

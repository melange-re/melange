let classify = function
  | `Stop -> 0
  | `Int n -> n + 1
  | `Pair (a, b) -> a + b
  | `Named "x" -> 20
  | `Named _ -> 21

let polymorphic flag = if flag then `Left 10 else `Right 20
let classify_lr = function `Left n -> n + 1 | `Right n -> n + 2
let trace = [| classify `Stop; classify (`Int 4); classify (`Pair (2, 3)); classify (`Named "x"); classify (`Named "y"); classify_lr (polymorphic true); classify_lr (polymorphic false) |]

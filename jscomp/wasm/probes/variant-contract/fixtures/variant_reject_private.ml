type secret = private Hide | Reveal of int

let reveal value =
  match value with
  | Hide -> 0
  | Reveal n -> n

type _ value =
  | Int : int -> int value
  | Bool : bool -> bool value
  | Pair : 'a value * 'b value -> ('a * 'b) value

let rec eval : type a. a value -> a = function
  | Int n -> n
  | Bool b -> b
  | Pair (left, right) -> eval left, eval right

let describe : type a. a value -> int = function
  | Int n -> n
  | Bool true -> 1
  | Bool false -> 0
  | Pair _ -> 10

let trace = [| describe (Int 7); describe (Bool true); describe (Pair (Int 1, Bool false)); fst (eval (Pair (Int 42, Bool true))) |]

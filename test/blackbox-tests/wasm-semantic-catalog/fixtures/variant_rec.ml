type token = Stop | Add of int

let rec sum tokens =
  match tokens with
  | [] -> 0
  | Stop :: rest -> sum rest
  | Add n :: rest -> n + sum rest

let answer = sum [ Add 40; Stop; Add 2; Add 0 ]
let trace = [| answer |]

type token = Stop | Add of int

let rec tail_length = function
  | [] -> 0
  | _ :: tl -> 1 + tail_length tl

let evaluate values =
  match values with
  | [] -> 0
  | Stop :: _ -> 1
  | Add n :: tl -> n + n + tail_length tl

let make_token n = Add n
let token = make_token 42
let stopped = Stop
let result = evaluate [Add 21]

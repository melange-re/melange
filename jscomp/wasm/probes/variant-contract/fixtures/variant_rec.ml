type token = Stop | Add of int

let rec total xs =
  match xs with
  | [] -> 0
  | Stop :: tl -> total tl
  | Add n :: tl -> n + total tl

let result = total [Add 20; Stop; Add 22]

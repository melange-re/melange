type payload =
  | Nothing
  | Step of bool * int
  | Call of (int -> int -> int -> int -> int -> int -> int -> int ->
             int -> int -> int -> int -> int -> int -> int -> int -> int)

(* One regular parameterized declaration, instantiated at every residual
   integer-argument width. The zero-wide example is a genuine [unit -> int]
   function payload, not an empty argument tuple synthesized by the contract. *)
type 'a arity = Arity of 'a
type empty = |

let sixteen a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 a16 =
  a1+a2+a3+a4+a5+a6+a7+a8+a9+a10+a11+a12+a13+a14+a15+a16

let boolean = true && not false
let partial = Call sixteen
let applied =
  match partial with
  | Nothing -> -1
  | Step (flag, n) -> if flag then n else -1
  | Call fn -> fn 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16

let result0 = let Arity fn = Arity (fun () -> 136) in fn ()
let result1 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15) in fn 16
let result2 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9 10 11 12 13 14) in fn 15 16
let result3 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9 10 11 12 13) in fn 14 15 16
let result4 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9 10 11 12) in fn 13 14 15 16
let result5 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9 10 11) in fn 12 13 14 15 16
let result6 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9 10) in fn 11 12 13 14 15 16
let result7 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8 9) in fn 10 11 12 13 14 15 16
let result8 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7 8) in fn 9 10 11 12 13 14 15 16
let result9 = let Arity fn = Arity (sixteen 1 2 3 4 5 6 7) in fn 8 9 10 11 12 13 14 15 16
let result10 = let Arity fn = Arity (sixteen 1 2 3 4 5 6) in fn 7 8 9 10 11 12 13 14 15 16
let result11 = let Arity fn = Arity (sixteen 1 2 3 4 5) in fn 6 7 8 9 10 11 12 13 14 15 16
let result12 = let Arity fn = Arity (sixteen 1 2 3 4) in fn 5 6 7 8 9 10 11 12 13 14 15 16
let result13 = let Arity fn = Arity (sixteen 1 2 3) in fn 4 5 6 7 8 9 10 11 12 13 14 15 16
let result14 = let Arity fn = Arity (sixteen 1 2) in fn 3 4 5 6 7 8 9 10 11 12 13 14 15 16
let result15 = let Arity fn = Arity (sixteen 1) in fn 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16
let result16 = let Arity fn = Arity sixteen in fn 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16
let results = [ result0; result1; result2; result3; result4; result5; result6;
                result7; result8; result9; result10; result11; result12; result13;
                result14; result15; result16 ]
let singleton = Nothing
let stepped = Step (true, 1)

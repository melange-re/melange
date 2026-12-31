let f17 a01 a02 a03 a04 a05 a06 a07 a08 a09 a10 a11 a12 a13 a14 a15 a16 a17 =
  a01 + a02 + a03 + a04 + a05 + a06 + a07 + a08 + a09 + a10 + a11 + a12 + a13 + a14 + a15 + a16 + a17

(* The declaration itself exceeds total arity 16 even though this first call
   supplies only one argument and therefore is not a 17-argument application. *)
let short = f17 1
let result = short 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17

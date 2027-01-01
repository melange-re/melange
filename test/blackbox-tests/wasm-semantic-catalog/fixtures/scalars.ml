let int_ops a b =
  [| a + b; a - b; a * b; a / b; a mod b; a land b; a lor b; a lxor b;
     a lsl 2; a lsr 1; a asr 1; compare a b |]

let float_ops a b =
  [| int_of_float (a +. b); int_of_float (a -. b); int_of_float (a *. b);
     int_of_float (a /. b); int_of_float (float_of_int (int_of_float a));
     if a < b then -1 else if a = b then 0 else 1 |]

let chars = [| Char.code 'A'; Char.code '\n'; Char.chr 66 |> Char.code |]
let trace = [| int_ops 17 5; float_ops 7.5 2.0; chars |]

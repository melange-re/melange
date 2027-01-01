let array_safe a index = try a.(index) with Invalid_argument _ -> -999
let bytes_safe b index = try Bytes.get b index |> Char.code with Invalid_argument _ -> -999
let string_safe s index = try String.get s index |> Char.code with Invalid_argument _ -> -999

let trace =
  [| array_safe [| 4; 5 |] (-1); array_safe [| 4; 5 |] 2; array_safe [| 4; 5 |] 1;
     bytes_safe (Bytes.of_string "ab") 2; bytes_safe (Bytes.of_string "ab") 1;
     string_safe "ab" 2; string_safe "ab" 1 |]

let text = "A\000B\255"
let bytes = Bytes.of_string text
let () = Bytes.set bytes 0 'C'
let safe_string_get index = try Char.code text.[index] with Invalid_argument _ -> -1
let safe_bytes_get index = try Char.code (Bytes.get bytes index) with Invalid_argument _ -> -1
let trace =
  [| String.length text; Bytes.length bytes; Char.code text.[0]; Char.code text.[1];
     Char.code text.[2]; Char.code text.[3]; Bytes.get bytes 0 |> Char.code;
     safe_string_get 4; safe_bytes_get 4; if String.get text 0 = Bytes.get bytes 0 then 1 else 0 |]

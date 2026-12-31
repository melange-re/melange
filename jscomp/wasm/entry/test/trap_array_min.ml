let index () = 99
let observed = try [| 1; 2 |].(index ()) with _ -> 42

external match_ : (unit -> 'a) -> 'a = "%match"
let trace = [| match_ (fun () -> 1) |]

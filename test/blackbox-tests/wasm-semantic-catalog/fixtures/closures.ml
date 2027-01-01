let zero () = 40
let one x = x + 1
let many a b c = a + b + c
let full = many 10 20 12
let partial = many 10 20
let overapplied = (fun x -> fun y -> fun z -> x + y + z) 1 2 3
let higher () = one

let trace = [| zero (); one 41; full; partial 12; overapplied; higher () 41 |]

type 'a common = Empty | One of 'a | Two of 'a * int

let empty_consumer = Empty
let from_consumer = One 20
let two_consumer = Two (20, 22)

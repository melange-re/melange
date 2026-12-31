let items = [| 1; 2; 4 |]
let first = items.(0)
let () = items.(1) <- 5
let second = items.(1)
let total = items.(0) + items.(1) + items.(2)
let length = Array.length items

exception Stop of int
let before = 4
let () = raise (Stop 17)
let unreachable_after = 99

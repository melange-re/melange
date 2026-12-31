exception E of int
let shared_exception = ref (E 41)
let shared_cell = ref 9
let throw_shared () : int = raise !shared_exception
let same_exception (candidate : exn) = candidate == !shared_exception
let dense n = n * 100 + 1

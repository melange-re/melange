type flat = { mutable x : int; mutable y : int }
let corrupt (alias : flat) = alias.y <- 0

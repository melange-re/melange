type box = { mutable value : int }

exception Shared_error of int

let shared = { value = 41 }
let make_shared value = { value }
let add left right = left + right
let dense left right = (left + right, left - right)

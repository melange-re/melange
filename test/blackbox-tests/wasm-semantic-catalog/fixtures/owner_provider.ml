type owned = { left : int; right : string }
type token = Stop | Add of int
let value = { left = 40; right = "owner" }
let make n = { left = n; right = "made" }
let answer record = record.left + String.length record.right

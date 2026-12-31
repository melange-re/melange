type box = { mutable value : int }
type fn_box = { callback : int -> int; prefix : string }
type function_alias = int -> int

exception Shared_error of int

let shared = { value = 41 }
let make_shared value = { value }
let add left right = left + right
let dense left right = (left + right, left - right)
let partial = add 41
let return_add left = fun middle right -> left + middle + right
let higher_order (fn : int -> int) (value : int) = fn (fn value)
let structured = { callback = (fun value -> value + 1); prefix = "justified" }
let pair = ((fun (value : int) -> value), (fun value -> value + 1))
let list = [ (fun value -> value + 2); (fun value -> value + 3) ]
let alias : function_alias = fun value -> value
let read_callback boxed = boxed.callback

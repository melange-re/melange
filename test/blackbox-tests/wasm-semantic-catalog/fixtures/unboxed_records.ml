type boxed = Boxed of int * string
type unboxed = Unboxed of int [@@unboxed]
type unboxed_float = Unboxed_float of float [@@unboxed]
type float_record = { x : float; y : float }
type record = { left : int; right : string }
type 'a pointer = { mutable value : 'a }

let boxed = Boxed (3, "x")
let unboxed = Unboxed 4
let unboxed_float = Unboxed_float 5.5
let floats = { x = 1.25; y = 2.75 }
let pointer = { value = "payload" }
let trace = [| (match boxed with Boxed (n, s) -> n + String.length s);
               (match unboxed with Unboxed n -> n);
               int_of_float (match unboxed_float with Unboxed_float f -> f +. 0.5);
               int_of_float (floats.x +. floats.y); String.length pointer.value |]

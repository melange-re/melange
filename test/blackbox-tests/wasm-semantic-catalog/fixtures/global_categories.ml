type category = Atomic | Integer | Pointer | Float | Unboxed | Global of categories
and categories = {
  mutable atomic : int * int;
  mutable integer : int;
  mutable pointer : int ref;
  mutable float : float;
  mutable unboxed : int;
}

let value = ref 1
let categories = [| Atomic; Integer; Pointer; Float; Unboxed |]
let global = Global { atomic = 1, 2; integer = 3; pointer = ref 4; float = 5.5; unboxed = 6 }
let trace = [| !value; Array.length categories |]

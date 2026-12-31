(* A JS/global external arrow value has no validated ML closure producer. *)
external unknown_function : int -> int = "unknown_ml_closure"
let apply_unknown () = unknown_function 1

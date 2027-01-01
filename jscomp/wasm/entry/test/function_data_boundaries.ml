(* Ordinary typed non-callable values retain supported parameter/return and
   mutation behavior; an unsafe cast of a scalar carries no callable evidence. *)
type flat = { mutable x : int; mutable y : int }
let identity_record (value : flat) = value
let identity_array (value : int array) = value
let identity_ref (value : int ref) = value
let identity_scalar (value : int) = value

let record_result =
  let returned = identity_record { x = 1; y = 2 } in
  returned.x <- 3;
  returned.x + returned.y

let array_result =
  let returned = identity_array [| 4; 5 |] in
  returned.(1) <- 6;
  returned.(0) + returned.(1)

let ref_result =
  let returned = identity_ref (ref 7) in
  returned := 8;
  !returned

let scalar_result = identity_scalar (Obj.magic 9)
let observed = (record_result * 10000) + (array_result * 100) + (ref_result * 10) + scalar_result

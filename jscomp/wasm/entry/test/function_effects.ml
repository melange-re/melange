(* Every check returns the expected positive result only when its fine-grained
   target/argument/body effects also match. Events are stored in reverse order. *)
let direct1_check =
  let events = ref [] and targets = ref 0 and arguments = ref 0 and bodies = ref 0 in
  let note code = events := code :: !events in
  let arg code = arguments := !arguments + 1; note code; code in
  let target fn = targets := !targets + 1; note 10; fn in
  let body value = bodies := !bodies + 1; note 90; value in
  let f x = body x in
  let result = (target f) (arg 21) in
  (match result, !events, !targets, !arguments, !bodies with
  | 21, [90; 10; 21], 1, 1, 1 -> result
  | _ -> -101)

let direct2_check =
  let events = ref [] and targets = ref 0 and arguments = ref 0 and bodies = ref 0 in
  let note code = events := code :: !events in
  let arg code = arguments := !arguments + 1; note code; code in
  let target fn = targets := !targets + 1; note 10; fn in
  let body value = bodies := !bodies + 1; note 90; value in
  let f x y = body ((x * 100) + y) in
  let result = (target f) (arg 21) (arg 22) in
  (match result, !events, !targets, !arguments, !bodies with
  | 2122, [90; 10; 22; 21], 1, 2, 1 -> result
  | _ -> -102)

let direct16_check =
  let events = ref [] and targets = ref 0 and arguments = ref 0 and bodies = ref 0 in
  let note code = events := code :: !events in
  let arg code = arguments := !arguments + 1; note code; code in
  let target fn = targets := !targets + 1; note 10; fn in
  let body value = bodies := !bodies + 1; note 90; value in
  let f a01 a02 a03 a04 a05 a06 a07 a08 a09 a10 a11 a12 a13 a14 a15 a16 =
    body (a01 + a02 + a03 + a04 + a05 + a06 + a07 + a08 + a09 + a10 + a11 + a12 + a13 + a14 + a15 + a16)
  in
  let result = (target f) (arg 1) (arg 2) (arg 3) (arg 4) (arg 5) (arg 6) (arg 7) (arg 8)
    (arg 9) (arg 10) (arg 11) (arg 12) (arg 13) (arg 14) (arg 15) (arg 16) in
  (match result, !events, !targets, !arguments, !bodies with
  | 136, [90; 10; 16; 15; 14; 13; 12; 11; 10; 9; 8; 7; 6; 5; 4; 3; 2; 1], 1, 16, 1 -> result
  | _ -> -103)

let partial_check =
  let events = ref [] and targets = ref 0 and arguments = ref 0 and bodies = ref 0 in
  let note code = events := code :: !events in
  let arg code = arguments := !arguments + 1; note code; code in
  let target fn = targets := !targets + 1; note 10; fn in
  let body value = bodies := !bodies + 1; note 90; value in
  let f x y = body ((x * 100) + y) in
  let pending = (target f) (arg 21) in
  let prefix_ok =
    (match !events, !targets, !arguments, !bodies with
    | [10; 21], 1, 1, 0 -> true
    | _ -> false)
  in
  let result = pending (arg 22) in
  (match prefix_ok, result, !events, !targets, !arguments, !bodies with
  | true, 2122, [90; 22; 10; 21], 1, 2, 1 -> result
  | _ -> -104)

let over_check =
  let events = ref [] and targets = ref 0 and arguments = ref 0 and bodies = ref 0 in
  let note code = events := code :: !events in
  let arg code = arguments := !arguments + 1; note code; code in
  let target fn = targets := !targets + 1; note 10; fn in
  let body value = bodies := !bodies + 1; note 90; value in
  let f a = ignore (body a); fun b -> ignore (body ((a * 100) + b)); fun c -> body ((a * 10000) + (b * 100) + c) in
  let result = (target f) (arg 21) (arg 22) (arg 23) in
  (match result, !events, !targets, !arguments, !bodies with
  | 212223, [90; 90; 90; 10; 23; 22; 21], 1, 3, 3 -> result
  | _ -> -105)

let nested_check =
  let events = ref [] and targets = ref 0 and arguments = ref 0 and bodies = ref 0 in
  let note code = events := code :: !events in
  let arg code = arguments := !arguments + 1; note code; code in
  let target fn = targets := !targets + 1; note 10; fn in
  let body value = bodies := !bodies + 1; note 90; value in
  let nested x =
    let cell = ref x in
    fun y -> cell := !cell + y; fun z -> cell := !cell + z; body !cell
  in
  let result = (target (nested 1)) (arg 2) (arg 3) in
  (match result, !events, !targets, !arguments, !bodies with
  | 6, [90; 10; 3; 2], 1, 2, 1 -> result
  | _ -> -106)

(* This is one actual unit argument, not an empty Lambda parameter list. *)
let unit_check =
  let events = ref [] in
  let unit_fn () = events := 90 :: !events; 42 in
  let result = unit_fn () in
  (match result, !events with 42, [90] -> result | _ -> -107)

let staged_control_check =
  let add3 x y z = x + y + z in
  let via_first x = add3 (10 + x) in
  let evaluate flag =
    let selected = if flag then add3 else via_first in
    selected 1 2 3
  in
  (match evaluate false, evaluate true, evaluate false with
  | 16, 6, 16 -> 16
  | _ -> -108)

let staged_residual_check =
  let add3 x y z = x + y + z in
  let first_stage x = add3 (10 + x) in
  let nested_stage x = fun y -> add3 (20 + x) y in
  let evaluate flag =
    let selected = if flag then first_stage else nested_stage in
    selected 1 2 3
  in
  (match evaluate false, evaluate true, evaluate false with
  | 26, 16, 26 -> 26
  | _ -> -109)

(* Zero Lambda parameters are an internal recursive-value activation.  The
   source function and its CMW signature retain their positive curried arrows. *)
let rec activation_nested = let offset = 1 in fun x -> fun y -> x + y + offset
let activation_direct = activation_nested 4 5
let activation_partial = let pending = activation_nested 4 in pending 5
let activation_over =
  let apply f x () = f x in
  (* The first source call returns a genuine second staged function. *)
  apply activation_nested 4 () 5

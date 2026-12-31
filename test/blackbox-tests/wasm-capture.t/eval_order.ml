let events = ref []
let target_count = ref 0
let argument_count = ref 0
let body_count = ref 0
let note n = events := n :: !events
let rec reverse list tail = match list with [] -> tail | head :: rest -> reverse rest (head :: tail)
let clear () = events := []; target_count := 0; argument_count := 0; body_count := 0
let argument n = incr argument_count; note n; n
let body n = incr body_count; note 90; n
let target tag = incr target_count; note 10; fun x y -> body ((tag * 100) + x + y)
let target_alias = target
let alias_identity = target_alias == target
let one () = target 1 (argument 21) 22
let two () = target 2 (argument 21) (argument 22)
let nested () = target 3 (target 4 (argument 41) (argument 42)) (argument 32)
let unit_target () = incr target_count; note 10; 17
let unit_result = unit_target ()
let zero_concept_is_a_constant = 0
let initial_unit_events = reverse !events []
let initial_unit_counters = (!target_count, !argument_count, !body_count)
let () = clear ()

let f16 a01 a02 a03 a04 a05 a06 a07 a08 a09 a10 a11 a12 a13 a14 a15 a16 =
  body (a01 + a02 + a03 + a04 + a05 + a06 + a07 + a08 + a09 + a10 + a11 + a12 + a13 + a14 + a15 + a16)
let target16 () = incr target_count; note 10; f16
let run16 () = target16 () (argument 1) (argument 2) (argument 3) (argument 4)
  (argument 5) (argument 6) (argument 7) (argument 8) (argument 9) (argument 10)
  (argument 11) (argument 12) (argument 13) (argument 14) (argument 15) (argument 16)
let pending = target16 () (argument 1) (argument 2) (argument 3) (argument 4)
  (argument 5) (argument 6) (argument 7) (argument 8)
let pending_events = reverse !events []
let pending_counters = (!target_count, !argument_count, !body_count)
let () = clear ()
let completed = pending (argument 9) (argument 10) (argument 11) (argument 12)
  (argument 13) (argument 14) (argument 15) (argument 16)
let completion_events = reverse !events []
let completion_counters = (!target_count, !argument_count, !body_count)

let prefix_results =
  let p01 = f16 1 in
  let p02 = f16 1 2 in
  let p03 = f16 1 2 3 in
  let p04 = f16 1 2 3 4 in
  let p05 = f16 1 2 3 4 5 in
  let p06 = f16 1 2 3 4 5 6 in
  let p07 = f16 1 2 3 4 5 6 7 in
  let p08 = f16 1 2 3 4 5 6 7 8 in
  let p09 = f16 1 2 3 4 5 6 7 8 9 in
  let p10 = f16 1 2 3 4 5 6 7 8 9 10 in
  let p11 = f16 1 2 3 4 5 6 7 8 9 10 11 in
  let p12 = f16 1 2 3 4 5 6 7 8 9 10 11 12 in
  let p13 = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 in
  let p14 = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 14 in
  let p15 = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 in
  [p01 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16;
   p02 3 4 5 6 7 8 9 10 11 12 13 14 15 16;
   p03 4 5 6 7 8 9 10 11 12 13 14 15 16;
   p04 5 6 7 8 9 10 11 12 13 14 15 16;
   p05 6 7 8 9 10 11 12 13 14 15 16;
   p06 7 8 9 10 11 12 13 14 15 16;
   p07 8 9 10 11 12 13 14 15 16;
   p08 9 10 11 12 13 14 15 16;
   p09 10 11 12 13 14 15 16;
   p10 11 12 13 14 15 16;
   p11 12 13 14 15 16; p12 13 14 15 16; p13 14 15 16;
   p14 15 16; p15 16; f16 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16]

let over a = fun b -> fun c -> fun d -> body ((a * 1000000) + (b * 10000) + (c * 100) + d)
(* This source callback is captured internally, never a host closure invocation. *)
let over_const x y = fun z -> body (x + y + z)
let over_const_results = [over_const 1 2 3; ((over_const 1) 2) 3]
let over_target () = incr target_count; note 10; over
let over_results = [over_target () 1 2 3 4; (over_target () 1) 2 3 4;
  ((over_target () 1) 2) 3 4; (((over_target () 1) 2) 3) 4]
let () = clear ()
let over_events () =
  clear ();
  let result = (((over_target ()) (argument 1)) (argument 2) (argument 3)) (argument 4) in
  (result, reverse !events [], !target_count, !argument_count, !body_count)

let over2 x y = fun z -> fun w -> body (x + y + z + w)
let over2_target () = incr target_count; note 10; over2
let over2_result = over2_target () (argument 1) (argument 2) (argument 3) (argument 4)
let over2_events = reverse !events []
let over2_counters = (!target_count, !argument_count, !body_count)

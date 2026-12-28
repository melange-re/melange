open Melangelib

let function_ params body =
  Lam.function_ ~params ~arity:(List.length params) ~body
    ~attr:Lambda.default_function_attribute

let apply ?(status = Lam.App_infer_full) name args =
  Lam.apply (Lam.var name) args
    { ap_loc = Location.none; ap_inlined = Default_inline; ap_status = status }

let nested_helpers ~recursive ~known count =
  let rec nest depth =
    if depth = 0 then Lam.unit
    else
      let name = Ident.create_local "helper" in
      let callback = Ident.create_local "callback" in
      let count = Ident.create_local "count" in
      let call =
        apply
          ~status:(if known then App_infer_full else App_na)
          callback
          [ Lam.var count; Lam.unit ]
      in
      let rest =
        if recursive then
          Lam.seq
            (nest (depth - 1))
            (apply name [ Lam.var callback; Lam.var count ])
        else nest (depth - 1)
      in
      let body = Lam.seq (Lam.while_ (Lam.var count) call) rest in
      let fn = function_ [ callback; count ] body in
      let fresh staged =
        let x = Ident.create_local "x" in
        let y = Ident.create_local "y" in
        if staged then function_ [ x ] (function_ [ y ] Lam.unit)
        else function_ [ x; y ] Lam.unit
      in
      let calls =
        Lam.seq
          (apply name [ fresh false; Lam.unit ])
          (apply name [ fresh (not known); Lam.unit ])
      in
      if recursive then Lam.letrec [ (name, fn) ] calls
      else Lam.let_ Strict name fn calls
  in
  nest count

let count_dispatchers output =
  let dispatchers = ref 0 in
  let rec visit (lam : Lam.t) =
    (match lam with
    | Lprim { primitive = Pjs_function_length; _ } -> incr dispatchers
    | _ -> ());
    Lam_iter.iter lam ~f:visit
  in
  List.iter output ~f:(function
    | Lam_group.Nop lam | Single (_, _, lam) -> visit lam
    | Recursive bindings -> List.iter bindings ~f:(fun (_, lam) -> visit lam));
  !dispatchers

let measure ~recursive ~known count =
  let input = nested_helpers ~recursive ~known count in
  let groups = [ Lam_group.Nop input ] in
  let before = Gc.allocated_bytes () in
  let output =
    Lam_pass_hoist_curry.hoist_curry ~export_idents:Ident.Set.empty input groups
  in
  let allocated = Gc.allocated_bytes () -. before in
  Alcotest.(check int)
    "all eligible helpers are normalized"
    (if known then 0 else count)
    (count_dispatchers output);
  ignore (Sys.opaque_identity output);
  allocated

let allocations ~recursive ~known () =
  let small = measure ~recursive ~known 64 in
  let large = measure ~recursive ~known 256 in
  (* Quadrupling the nesting allows six times the allocations, including
     identifier-map growth, but rejects repeated walks of every nested body.
     Measure the pass itself so unrelated compiler work cannot hide its cost. *)
  if large > small *. 6. then
    Alcotest.failf "quadrupling callback nesting allocated %.0f -> %.0f bytes"
      small large

let preserve_unrelated_groups () =
  let helper = nested_helpers ~recursive:true ~known:false 1 in
  let id = Ident.create_local "unrelated" in
  let param = Ident.create_local "x" in
  let other =
    Lam_group.Single (Strict, id, function_ [ param ] (Lam.var param))
  in
  let groups = [ Lam_group.Nop helper; other ] in
  match
    Lam_pass_hoist_curry.hoist_curry ~export_idents:Ident.Set.empty helper
      groups
  with
  | [ _; unchanged ] ->
      Alcotest.(check bool)
        "reuse unrelated definitions" true (unchanged == other)
  | _ -> Alcotest.fail "unexpected groups"

let first_stage_arities () =
  let params len = List.init ~len ~f:(fun _ -> Ident.create_local "x") in
  let fresh n =
    function_ (params n)
      (if n = 5 then Lam.unit else function_ (params (5 - n)) Lam.unit)
  in
  let check arity first second expected =
    let loop = Ident.create_local "loop" in
    let f = Ident.create_local "f" in
    let cond = Ident.create_local "cond" in
    let args = List.init ~len:arity ~f:(fun _ -> Lam.unit) in
    let body = Lam.while_ (Lam.var cond) (apply ~status:App_na f args) in
    let call arg = apply loop [ arg; Lam.unit ] in
    let input =
      Lam.let_ Strict loop
        (function_ [ f; cond ] body)
        (Lam.seq (call (fresh first)) (call (fresh second)))
    in
    let output =
      Lam_pass_hoist_curry.hoist_curry ~export_idents:Ident.Set.empty input
        [ Lam_group.Nop input ]
    in
    Alcotest.(check int) "dispatchers" expected (count_dispatchers output)
  in
  check 4 2 3 1;
  check 2 1 3 1;
  check 2 3 4 0;
  check 2 1 4 0;
  check 5 4 5 0;
  check 4 2 1 1;
  check 4 4 3 1

let suite =
  [
    ("first-stage arities", `Quick, first_stage_arities);
    ("unrelated definitions", `Quick, preserve_unrelated_groups);
    ("nested helpers", `Quick, allocations ~recursive:false ~known:false);
    ( "nested recursive workers",
      `Quick,
      allocations ~recursive:true ~known:false );
    ("known callback arities", `Quick, allocations ~recursive:false ~known:true);
  ]

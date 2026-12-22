open Melangelib

(* Feed the record binding straight to let simplification. Earlier passes can
   remove the dead reads and reduce the application before we reach it. *)
let record_captures () =
  let id = Ident.create_local in
  let r = id "r" and x = id "x" and y = id "y" and mutate = id "mutate" in
  let prim primitive args = Lam.prim ~loc:Location.none ~primitive ~args in
  let field =
    prim
      (Pfield (0, Fld_record { name = "x"; mutable_flag = Immutable }))
      [ Lam.var r ]
  in
  let apply f args =
    Lam.apply f args
      {
        ap_loc = Location.none;
        ap_inlined = Default_inline;
        ap_status = App_na;
      }
  in
  let bump = apply (Lam.var mutate) [ Lam.unit ] in
  let read = Lam.var x in
  let simplify body =
    Lam_pass_lets_dce.simplify_lets (Lam.let_ StrictOpt x field body)
  in
  let check label body =
    match simplify body with
    | Llet (_, v, rhs, rest)
      when Lam.eq_approx field rhs
           && Lam_hit.hit_variable v rest
           && Lam_hit.hit_variable mutate rest
           && (not (Lam_hit.hit_variable r rest))
           && not (Lam_hit.hit_variable y rest) ->
        ()
    | result ->
        Alcotest.failf "%s lost the capture: %a" label Lam_print.lambda result
  in
  let after = Lam.seq bump read in
  let unused = prim Pnegint [ read ] in
  check "dead alias" (Lam.let_ Alias y unused after);
  check "dead strictopt" (Lam.let_ StrictOpt y unused after);
  check "dead variable" (Lam.let_ Alias y read after);
  check "live alias" (Lam.let_ Alias y read (Lam.seq bump (Lam.var y)));
  check "handler" (Lam.try_ bump (id "exn") read);
  check "static exit"
    (Lam.staticcatch (Lam.seq bump (Lam.staticraise 1 [])) (1, []) read);
  let fn params body =
    Lam.function_ ~attr:Lambda.default_function_attribute ~params
      ~arity:(List.length params) ~body
  in
  let a = id "a" and b = id "b" in
  let sub = fn [ a; b ] (prim Psubint [ Lam.var b; Lam.var a ]) in
  check "immediate application" (apply sub [ read; bump ]);
  let result = simplify (Lam.let_ StrictOpt y (fn [ a ] read) read) in
  Alcotest.(check bool) "dead closure" true (Lam.eq_approx result field)

let suite = [ ("single live read", `Quick, record_captures) ]

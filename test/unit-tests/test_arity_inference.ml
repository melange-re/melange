open Melangelib

let measure ?(shared = false) ?(opaque = false) count =
  let loc = Debuginfo.Scoped_location.Loc_unknown in
  let function_ params body =
    Lambda.lfunction ~kind:Curried
      ~params:(List.map params ~f:(fun p -> (p, Lambda.Pgenval)))
      ~return:Pgenval ~body ~loc
      ~attr:{ Lambda.default_function_attribute with inline = Never_inline }
  in
  let apply fn args =
    Lambda.Lapply
      {
        ap_func = fn;
        ap_args = args;
        ap_loc = loc;
        ap_tailcall = Default_tailcall;
        ap_inlined = Default_inline;
        ap_specialised = Default_specialise;
        ap_arity = Arity_unknown;
      }
  in
  let names = Array.init count ~f:(fun _ -> Ident.create_local "next") in
  let sink = Ident.create_local "sink" in
  let sink_param = Ident.create_local "fn" in
  let seed =
    function_
      [ Ident.create_local "x"; Ident.create_local "y" ]
      Lambda.lambda_unit
  in
  let seed = if opaque then Lambda.Lprim (Popaque, [ seed ], loc) else seed in
  let body = ref (apply (Lambda.Lvar names.(0)) [ seed ]) in
  for i = 0 to count - 1 do
    let param = Ident.create_local "fn" in
    let call =
      if i = count - 1 then
        apply (Lambda.Lvar param) [ Lambda.lambda_unit; Lambda.lambda_unit ]
      else apply (Lambda.Lvar names.(i + 1)) [ Lambda.Lvar param ]
    in
    let call =
      if shared then
        Lambda.Lsequence (apply (Lambda.Lvar sink) [ Lambda.Lvar param ], call)
      else call
    in
    body :=
      Lambda.Llet (Strict, Pgenval, names.(i), function_ [ param ] call, !body)
  done;
  if shared then
    body :=
      Lambda.Llet
        ( Strict,
          Pgenval,
          sink,
          function_ [ sink_param ]
            (apply (Lambda.Lvar sink_param)
               [ Lambda.lambda_unit; Lambda.lambda_unit ]),
          !body );
  let input =
    Lambda.Lsequence
      ( !body,
        Lambda.Lprim (Pmakeblock (0, Blk_module [], Immutable, None), [], loc)
      )
  in
  let saved = !Clflags.dont_write_files in
  Clflags.dont_write_files := true;
  Fun.protect
    ~finally:(fun () -> Clflags.dont_write_files := saved)
    (fun () ->
      Translmod.reset ();
      let before = Gc.allocated_bytes () in
      let output =
        Lam_compile_main.compile ~package_info:Js_packages_info.empty
          "arity_inference" input
      in
      let allocated = Gc.allocated_bytes () -. before in
      ignore (Sys.opaque_identity output);
      allocated)

let helper_chain_allocations () =
  let small = measure 2048 in
  let large = measure 8192 in
  (* Quadrupling the input allows six times the allocations, leaving room for
     compiler and platform differences while rejecting quadratic rescanning. *)
  if large > small *. 6. then
    Alcotest.failf "quadrupling the helper chain allocated %.0f -> %.0f bytes"
      small large

let shared_argument_allocations () =
  (* Every helper calls the same sink. Revealing the seed's arity must not
     repeatedly rescan the sink's other arguments as the chain is inferred.
     The opaque control compiles the same graph without inferring the seed. *)
  let unknown = measure ~shared:true ~opaque:true 2048 in
  let known = measure ~shared:true 2048 in
  if known > unknown *. 1.5 then
    Alcotest.failf "revealing the callback arity allocated %.0f -> %.0f bytes"
      unknown known

let suite =
  [
    ("helper chain allocations", `Quick, helper_chain_allocations);
    ("shared argument allocations", `Quick, shared_argument_allocations);
  ]

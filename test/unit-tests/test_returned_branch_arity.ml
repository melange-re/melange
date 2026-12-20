open Melangelib

let measure ~opaque count =
  let loc = Debuginfo.Scoped_location.Loc_unknown in
  let function_ params body =
    Lambda.lfunction ~kind:Curried
      ~params:(List.map params ~f:(fun p -> (p, Lambda.Pgenval)))
      ~return:Pgenval ~body ~loc
      ~attr:{ Lambda.default_function_attribute with inline = Never_inline }
  in
  let apply_expression fn args =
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
  let apply fn args = apply_expression (Lambda.Lvar fn) args in
  let hide value = Lambda.Lprim (Popaque, [ value ], loc) in
  let params = List.init ~len:count ~f:(fun _ -> Ident.create_local "fn") in
  let loop = Ident.create_local "loop" in
  let sink = Ident.create_local "sink" in
  let sink_param = Ident.create_local "fn" in
  let selected =
    Lambda.Lswitch
      ( hide Lambda.lambda_unit,
        {
          sw_numconsts = count;
          sw_consts =
            List.mapi (List.rev params) ~f:(fun i p -> (i, Lambda.Lvar p));
          sw_numblocks = 0;
          sw_blocks = [];
          sw_failaction = None;
          sw_names = None;
        },
        loc )
  in
  let calls =
    List.fold_left (List.init ~len:16 ~f:Fun.id) ~init:Lambda.lambda_unit
      ~f:(fun body _ ->
        Lambda.Lsequence
          (apply sink [ apply_expression selected [ Lambda.lambda_unit ] ], body))
  in
  let shifted =
    match params with
    | [] -> assert false
    | _ :: rest -> List.append rest [ List.hd (List.rev params) ]
  in
  let loop_body =
    Lambda.Lifthenelse
      ( hide (Lambda.Lconst (Lambda.const_int 1)),
        calls,
        apply loop (List.map shifted ~f:(fun p -> Lambda.Lvar p)) )
  in
  let seed =
    function_
      [ Ident.create_local "x"; Ident.create_local "y" ]
      Lambda.lambda_unit
  in
  let seed =
    function_
      [ Ident.create_local "unit" ]
      (Lambda.Lsequence (hide Lambda.lambda_unit, seed))
  in
  let seed = if opaque then hide seed else seed in
  let seed_id = Ident.create_local "seed" in
  let loop_def =
    match function_ params loop_body with
    | Lambda.Lfunction def -> def
    | _ -> assert false
  in
  let input =
    Lambda.Llet
      ( Strict,
        Pgenval,
        sink,
        function_ [ sink_param ]
          (apply sink_param [ Lambda.lambda_unit; Lambda.lambda_unit ]),
        Lambda.Lletrec
          ( [ { id = loop; def = loop_def } ],
            Lambda.Llet
              ( Strict,
                Pgenval,
                seed_id,
                seed,
                apply loop (List.map params ~f:(fun _ -> Lambda.Lvar seed_id))
              ) ) )
  in
  let input =
    Lambda.Lsequence
      ( input,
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
          "returned_branch_arity" input
      in
      let allocated = Gc.allocated_bytes () -. before in
      ignore (Sys.opaque_identity output);
      allocated)

let branch_allocations () =
  let unknown = measure ~opaque:true 256 in
  let known = measure ~opaque:false 256 in
  (* Inferring the result of a switch-selected call must not repeatedly scan
     already known callee branches. The opaque control compiles the same graph
     without inferring the seed's arity. *)
  if known > unknown *. 1.5 then
    Alcotest.failf "revealing branch arities allocated %.0f -> %.0f bytes"
      unknown known

let suite = [ ("returned branch allocations", `Quick, branch_allocations) ]

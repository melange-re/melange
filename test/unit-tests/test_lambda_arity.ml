open Melangelib

let staged_application_allocations () =
  let stages = 128 in
  let fn = Ident.create_local "staged" in
  let meta =
    Lam_stats.make ~export_idents:[] ~export_ident_sets:Ident.Set.empty
  in
  Ident.Hashtbl.add meta.ident_tbl ~key:fn
    ~data:
      (Lam_id_kind.FunctionId
         {
           arity = Lam_arity.info (List.init ~len:stages ~f:(fun _ -> 1)) false;
           lambda = None;
           call_summary = Lam_call_summary.Unknown;
         });
  let input =
    Lam.apply (Lam.var fn)
      (List.init ~len:stages ~f:(fun _ -> Lam.unit))
      {
        ap_loc = Location.none;
        ap_inlined = Default_inline;
        ap_status = App_na;
      }
  in
  let before = Gc.allocated_bytes () in
  let output = Lam_pass_alpha_conversion.alpha_conversion meta input in
  let allocated = Gc.allocated_bytes () -. before in
  ignore (Sys.opaque_identity output);
  (* Allow ample space per stage without depending on execution time. Revisiting
     every previously normalized stage instead allocates tens of megabytes. *)
  let limit = stages * 4096 in
  if allocated > float_of_int limit then
    Alcotest.failf "normalizing %d stages allocated %.0f bytes (limit %d)"
      stages allocated limit

let suite =
  [ ("staged application allocations", `Quick, staged_application_allocations) ]

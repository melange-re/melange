(* Exercise the production-candidate library from the private probe library.
   There is deliberately no link to the current fixed-width lowerer. *)
let checked_layout () =
  let owner =
    match
      General_call_contract.Owner.of_typed_unit
        ~compilation_unit:"General_call_contract_probe"
        ~typed_unit_evidence:"Typedtree@probe-v1"
    with
    | Ok value -> value
    | Error message -> invalid_arg message
  in
  let identifier stamp =
    match General_call_contract.Identity.of_typed_binder ~owner ~stamp with
    | Ok value -> value
    | Error message -> invalid_arg message
  in
  let parameters =
    List.init 17 (fun index ->
        General_call_contract.Source.ordinary
          ~label:General_call_contract.Source.Nolabel
          ~runtime:(identifier (index + 1001))
          ~source_binder:(identifier (index + 1)))
  in
  let authority =
    match
      General_call_contract.Source.make ~owner ~declaration:(identifier 9000)
        ~captures:[] ~parameters
        ~stages:[ General_call_contract.Source.Arguments 17 ]
    with
    | Ok value -> value
    | Error message -> invalid_arg message
  in
  let engine =
    {
      General_call_contract.Runtime.execute =
        (fun _ -> Ok General_call_contract.Runtime.unit);
      activate_default = (fun _ -> Error "no optional authority in this probe");
    }
  in
  match General_call_contract.Runtime.make authority ~captures:[] ~engine with
  | Ok _ -> ()
  | Error message -> invalid_arg message

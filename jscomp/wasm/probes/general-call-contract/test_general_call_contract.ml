module C = General_call_contract

let checks = ref 0
let failures = ref 0
let fail message = raise (Failure message)
let get = function Ok value -> value | Error message -> fail message
let none = function None -> () | Some _ -> fail "unexpected value"

let record name test =
  incr checks;
  match test () with
  | () -> Printf.printf "ok %03d %s\n" !checks name
  | exception Failure message ->
      incr failures;
      Printf.printf "FAIL %03d %s: %s\n" !checks name message
  | exception exn ->
      incr failures;
      Printf.printf "FAIL %03d %s: %s\n" !checks name (Printexc.to_string exn)

let check condition message = if not condition then fail message
let reject = function Ok _ -> fail "expected checked refusal" | Error _ -> ()

let reject_with expected = function
  | Ok _ -> fail ("accepted instead of refusing: " ^ expected)
  | Error actual when String.equal actual expected -> ()
  | Error actual -> fail ("wrong refusal: " ^ actual ^ "; expected: " ^ expected)

let owner =
  get
    (C.Owner.of_typed_unit ~compilation_unit:"General_contract_probe"
       ~typed_unit_evidence:"Typedtree@probe-v1")

let identity stamp = get (C.Identity.of_typed_binder ~owner ~stamp)

let intern ?(mutable_ = false) stamp =
  C.Source.capture (identity stamp)
    (if mutable_ then C.Source.Mutable_capture else C.Source.Immutable_capture)

let plain ?(label = C.Source.Nolabel) stamp =
  C.Source.ordinary ~label
    ~runtime:(identity (stamp + 1000))
    ~source_binder:(identity stamp)

let labelled ~name stamp = plain ~label:(C.Source.Labelled name) stamp

let optional ?default ~name stamp =
  C.Source.optional ~label:name
    ~runtime:(identity (stamp + 1000))
    ~source_binder:(identity stamp) ?default ()

let fresh_declaration = ref 8000

let authority ?(captures = []) ~name parameters stages =
  incr fresh_declaration;
  ignore name;
  get
    (C.Source.make ~owner
       ~declaration:(identity !fresh_declaration)
       ~parameters ~stages ~captures)

let ints first last =
  List.init (last - first + 1) (fun offset -> C.Runtime.int (first + offset))

let no_default _ = Error "no typed default engine"
let engine execute = { C.Runtime.execute; activate_default = no_default }
let silent = engine (fun _ -> Error "silent engine cannot execute")
let integer value = get (C.Runtime.as_int value)
let vector_ints vector = List.map integer (C.Vector.to_list vector)
let sum_values values = List.fold_left ( + ) 0 (List.map integer values)

let sum17 =
  engine (fun execution ->
      let values = C.Runtime.execution_arguments execution in
      if C.Vector.count values <> 17 then
        Error "exact 17 argument vector required"
      else Ok (C.Runtime.int (List.fold_left ( + ) 0 (vector_ints values))))

(* The engine represents already-lowered continuations, not an OCaml evaluator. *)
let rec staged_sum : C.Runtime.engine =
  {
    execute =
      (fun execution ->
        let accumulated =
          List.fold_left
            (fun total frame ->
              total + List.fold_left ( + ) 0 (vector_ints frame))
            0
            (C.Vector.to_list (C.Runtime.execution_history execution))
        in
        let sum =
          accumulated
          + List.fold_left ( + ) 0
              (vector_ints (C.Runtime.execution_arguments execution))
        in
        match
          C.Source.stages_after
            (C.Runtime.authority (C.Runtime.execution_self execution))
            (C.Runtime.execution_stage_index execution)
        with
        | [] -> Ok (C.Runtime.int sum)
        | _ ->
            get
              (C.Runtime.enter_stage execution
                 ~next_stage:
                   (C.Runtime.authority (C.Runtime.execution_self execution))
                 ~engine:staged_sum)
            |> C.Runtime.callable_value
            |> fun value -> Ok value);
    activate_default = no_default;
  }

let sum =
  engine (fun execution ->
      let current =
        List.fold_left ( + ) 0
          (vector_ints (C.Runtime.execution_arguments execution))
      in
      let previous =
        List.fold_left
          (fun total frame ->
            total + List.fold_left ( + ) 0 (vector_ints frame))
          0
          (C.Vector.to_list (C.Runtime.execution_history execution))
      in
      Ok (C.Runtime.int (current + previous)))

let fresh ?(captures = []) ?(engine = staged_sum) ~name parameters stages =
  let actual_captures =
    List.map
      (fun (specification : C.Source.capture) ->
        C.Runtime.immutable_capture specification.identity (C.Runtime.int 0))
      captures
  in
  get
    (C.Runtime.make ~captures:actual_captures ~engine
       (authority ~captures ~name parameters stages))

let seventeen = List.init 17 (fun index -> plain (index + 1))
let apply callable arguments = C.Runtime.apply_positional callable arguments

let expect_int expected = function
  | C.Runtime.Int actual when actual = expected -> ()
  | C.Runtime.Int actual ->
      fail (Printf.sprintf "expected integer %d got %d" expected actual)
  | _ -> fail (Printf.sprintf "expected integer %d" expected)

let expect_final = function
  | C.Runtime.Callable_value _ -> fail "expected final result"
  | value -> value

let residual = function
  | C.Runtime.Callable_value callable -> callable
  | _ -> fail "expected checked residual"

let calls () =
  record "ordinary curried three stages" (fun () ->
      let callable =
        fresh ~name:"direct"
          [ plain 1; plain 2; plain 3 ]
          [ C.Source.Arguments 1; C.Source.Arguments 1; C.Source.Arguments 1 ]
      in
      let first = get (apply callable (ints 1 1)) |> residual in
      check (C.Runtime.stage_index first = 1) "first stage did not advance";
      let second = get (apply first (ints 2 2)) |> residual in
      check
        (C.Vector.count (C.Runtime.pending second) = 1)
        "wrong pending source width";
      apply second (ints 3 3) |> get |> expect_final |> expect_int 6);
  record "17 ordinary direct" (fun () ->
      apply
        (fresh ~engine:sum17 ~name:"dense" seventeen [ C.Source.Arguments 17 ])
        (ints 1 17)
      |> get |> expect_final |> expect_int 153);
  record "17 staged" (fun () ->
      apply
        (fresh ~name:"staged" seventeen
           [ C.Source.Arguments 4; C.Source.Arguments 13 ])
        (ints 1 17)
      |> get |> expect_final |> expect_int 153);
  record "17 uncurried with residual" (fun () ->
      let callable =
        fresh ~name:"uncurried" seventeen
          [ C.Source.Arguments 4; C.Source.Arguments 13 ]
      in
      let partial = get (apply callable (ints 1 4)) |> residual in
      check (C.Runtime.stage_index partial = 1) "wrong remaining source stage";
      check
        (C.Vector.count (C.Runtime.pending partial) = 13)
        "remaining vector is not exact 13";
      check
        ((C.Runtime.argument_root partial).root_count = 0)
        "manufactured occupied arguments";
      apply partial (ints 5 17) |> get |> expect_final |> expect_int 153);
  record "separate stage functions with 17 parameters (5 + 5 + 7)" (fun () ->
      let callable =
        fresh ~name:"wide" seventeen
          [ C.Source.Arguments 5; C.Source.Arguments 5; C.Source.Arguments 7 ]
      in
      let first = get (apply callable (ints 1 5)) |> residual in
      let second = get (apply first (ints 6 10)) |> residual in
      check (C.Runtime.stage_index second = 2) "wrong third stage";
      apply second (ints 11 17) |> get |> expect_final |> expect_int 153);
  record "arbitrary source 257 straightline" (fun () ->
      let parameters = List.init 257 (fun index -> plain (index + 3000)) in
      apply
        (fresh ~engine:sum ~name:"large" parameters [ C.Source.Arguments 257 ])
        (ints 1 257)
      |> get |> expect_final |> expect_int 33153);
  record "partial pending is not completed or padded" (fun () ->
      let partial =
        apply
          (fresh ~name:"dense" seventeen [ C.Source.Arguments 17 ])
          (ints 1 16)
        |> get |> residual
      in
      check
        (C.Runtime.stage_index partial = 0)
        "incomplete application advanced stage";
      check (C.Runtime.supplied_count partial = 16) "wrong bound count";
      check
        (C.Vector.count (C.Runtime.pending partial) = 17)
        "manufactured filler or truncation";
      check
        ((C.Runtime.argument_root partial).root_count = 16)
        "wrong root count";
      ignore (apply partial (ints 17 17) |> get |> expect_final));
  record "wrong vector upper bound" (fun () ->
      C.Vector.get (C.Vector.of_list (ints 1 16)) 16 |> reject);
  record "negative vector bounds" (fun () ->
      C.Vector.get (C.Vector.of_list (ints 1 17)) (-1) |> reject);
  record "all 18 physical partitions and packet extents of 17" (fun () ->
      let values = C.Vector.of_list (ints 1 17) in
      List.iter
        (fun split ->
          let left = get (C.Vector.take values split) in
          let right = get (C.Vector.drop values split) in
          check
            (C.Vector.count left = split && C.Vector.capacity left = split)
            "left partition physical extent differs from occupancy";
          check
            (C.Vector.count right = 17 - split
            && C.Vector.capacity right = 17 - split)
            "right partition physical extent differs from occupancy";
          check
            (C.Vector.append left right = values)
            "partition changed argument order";
          let callable =
            fresh ~engine:sum17 ~name:"partition" seventeen
              [ C.Source.Arguments 17 ]
          in
          let registration =
            get
              (C.Emitter.register_code
                 (C.Runtime.authority callable)
                 ~code_identity:"partition")
          in
          let operands =
            get (C.Runtime.positional_operands callable (ints 1 split))
          in
          let packet = get (C.Emitter.invoke registration callable operands) in
          check
            (packet.argument_count = split && packet.argument_capacity = 17)
            "packet logical width must remain 17 while its concrete occupancy \
             changes";
          check
            (C.Vector.count packet.arguments = 17)
            "packet changed its logical argument extent";
          C.Emitter.validate registration packet |> get)
        (List.init 18 Fun.id);
      C.Vector.take values 18 |> reject;
      C.Vector.drop values (-1) |> reject);
  record "all 16 positive two-stage source partitions of 17" (fun () ->
      List.iter
        (fun first ->
          apply
            (fresh ~name:"partitioned-source" seventeen
               [ C.Source.Arguments first; C.Source.Arguments (17 - first) ])
            (ints 1 17)
          |> get |> expect_final |> expect_int 153)
        (List.init 16 (fun index -> index + 1)));
  record "nested curried overapplication reaches exact continuation" (fun () ->
      apply
        (fresh ~name:"curried-overapply"
           [ plain 1; plain 2; plain 3 ]
           [ C.Source.Arguments 1; C.Source.Arguments 1; C.Source.Arguments 1 ])
        (ints 1 3)
      |> get |> expect_final |> expect_int 6);
  record "overapplication to integer refusal" (fun () ->
      apply
        (fresh ~engine:sum17 ~name:"dense" seventeen [ C.Source.Arguments 17 ])
        (ints 1 18)
      |> reject);
  record "wrong capture count" (fun () ->
      let capture = intern 50 in
      C.Runtime.make ~captures:[] ~engine:silent
        (authority ~captures:[ capture ] ~name:"captures"
           [ plain 51 ]
           [ C.Source.Arguments 1 ])
      |> reject);
  record "wrong capture identity" (fun () ->
      let expected = intern 50 in
      let actual =
        C.Runtime.immutable_capture (identity 51) (C.Runtime.int 7)
      in
      C.Runtime.make ~captures:[ actual ] ~engine:silent
        (authority ~captures:[ expected ] ~name:"captures"
           [ plain 51 ]
           [ C.Source.Arguments 1 ])
      |> reject);
  record "foreign opaque is never callable" (fun () ->
      C.Runtime.as_callable (C.Runtime.foreign_opaque "external") |> reject);
  record "foreign owner and negative identity cannot mint authority" (fun () ->
      C.Owner.of_typed_unit ~compilation_unit:"" ~typed_unit_evidence:"missing"
      |> reject;
      C.Owner.of_typed_unit ~compilation_unit:"Present" ~typed_unit_evidence:""
      |> reject;
      C.Identity.of_typed_binder ~owner ~stamp:(-1) |> reject;
      let other_owner =
        get
          (C.Owner.of_typed_unit ~compilation_unit:"Other"
             ~typed_unit_evidence:"Typedtree@other")
      in
      let foreign =
        get (C.Identity.of_typed_binder ~owner:other_owner ~stamp:1)
      in
      C.Source.make ~owner ~declaration:foreign
        ~parameters:[ plain 1 ]
        ~stages:[ C.Source.Arguments 1 ] ~captures:[]
      |> reject;
      let foreign_parameter =
        C.Source.ordinary ~label:C.Source.Nolabel ~runtime:foreign
          ~source_binder:foreign
      in
      C.Source.make ~owner ~declaration:(identity 9900)
        ~parameters:[ foreign_parameter ] ~stages:[ C.Source.Arguments 1 ]
        ~captures:[]
      |> reject);
  record "root count capacity and stage boundaries" (fun () ->
      let callable = fresh ~name:"root" seventeen [ C.Source.Arguments 17 ] in
      let authority = C.Runtime.authority callable in
      let pending = C.Runtime.pending callable in
      check
        ((C.Runtime.argument_root callable).root_count = 0)
        "empty root manufactured arguments";
      C.Runtime.check_extent authority ~stage:0 ~kind:`Arguments ~count:0
        pending
      |> get |> ignore;
      C.Runtime.check_extent authority ~stage:0 ~kind:`Arguments ~count:18
        pending
      |> reject;
      C.Runtime.check_extent authority ~stage:0 ~kind:`Arguments ~count:(-1)
        pending
      |> reject;
      C.Runtime.check_extent authority ~stage:(-1) ~kind:`Arguments ~count:0
        pending
      |> reject;
      C.Runtime.check_extent authority ~stage:1 ~kind:`Arguments ~count:0
        pending
      |> reject);
  record "wrong scalar representation refusal" (fun () ->
      C.Runtime.as_int C.Runtime.unit |> reject);
  record "source arity 17 is not 16 plus unit" (fun () ->
      check (List.length seventeen = 17) "wrong source width";
      List.iter
        (fun parameter ->
          check
            (match (parameter : C.Source.parameter).runtime_parameter with
            | Some _ -> true
            | None -> false)
            "runtime slot missing")
        seventeen);
  record "emitter exact 17 and count capacity" (fun () ->
      let callable = fresh ~name:"direct" seventeen [ C.Source.Arguments 17 ] in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"general_probe_dense17")
      in
      let packet =
        get
          (C.Emitter.invoke registration callable
             (get (C.Runtime.positional_operands callable (ints 1 17))))
      in
      check
        (packet.argument_count = 17 && packet.argument_capacity = 17)
        "packet width";
      check
        (packet.capture_count = 0 && packet.capture_capacity = 0)
        "packet roots";
      C.Emitter.validate registration packet |> get);
  record "emitter sparse packet retains no filler and wrong packet rejects"
    (fun () ->
      let callable = fresh ~name:"dense" seventeen [ C.Source.Arguments 17 ] in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"general_probe_dense17")
      in
      let packet =
        get
          (C.Emitter.invoke registration callable
             (get (C.Runtime.positional_operands callable (ints 1 16))))
      in
      check
        (packet.argument_count = 16 && packet.argument_capacity = 17)
        "partial logical extent was confused with bound-field count";
      C.Emitter.validate registration packet |> get;
      let other = fresh ~name:"other" seventeen [ C.Source.Arguments 17 ] in
      C.Emitter.validate
        (get
           (C.Emitter.register_code
              (C.Runtime.authority other)
              ~code_identity:"other"))
        packet
      |> reject)

let labels () =
  record "plain curried with labelled residual" (fun () ->
      let source =
        fresh ~name:"labels"
          [ plain 1; labelled ~name:"b" 2; plain 3 ]
          [ C.Source.Arguments 3 ]
      in
      let first =
        C.Staging.prepare source
          [
            C.Staging.Labelled ("b", C.Runtime.int 2);
            C.Staging.Positional (C.Runtime.int 1);
          ]
        |> get |> C.Staging.apply |> get |> residual
      in
      check (C.Runtime.supplied_count first = 2) "wrong residual occupied count";
      C.Staging.prepare first [ C.Staging.Positional (C.Runtime.int 3) ]
      |> get |> C.Staging.apply |> get |> expect_final |> expect_int 6);
  record "label first then remaining positionals" (fun () ->
      let source =
        fresh ~name:"labels"
          [ plain 1; labelled ~name:"b" 2; plain 3 ]
          [ C.Source.Arguments 3 ]
      in
      C.Staging.prepare source
        [
          C.Staging.Labelled ("b", C.Runtime.int 2);
          C.Staging.Positional (C.Runtime.int 1);
          C.Staging.Positional (C.Runtime.int 3);
        ]
      |> get |> C.Staging.apply |> get |> expect_final |> expect_int 6);
  record "duplicate label in one source group" (fun () ->
      let source =
        fresh ~name:"labels"
          [ plain 1; labelled ~name:"b" 2 ]
          [ C.Source.Arguments 2 ]
      in
      C.Staging.prepare source
        [
          C.Staging.Labelled ("b", C.Runtime.int 2);
          C.Staging.Labelled ("b", C.Runtime.int 4);
        ]
      |> reject);
  record "already bound label across partial" (fun () ->
      let source =
        fresh ~name:"labels"
          [ plain 1; labelled ~name:"b" 2 ]
          [ C.Source.Arguments 2 ]
      in
      let partial =
        C.Staging.prepare source [ C.Staging.Labelled ("b", C.Runtime.int 2) ]
        |> get |> C.Staging.apply |> get |> residual
      in
      C.Staging.prepare partial [ C.Staging.Labelled ("b", C.Runtime.int 3) ]
      |> reject);
  record "wrong label refused" (fun () ->
      let source =
        fresh ~name:"labels" [ labelled ~name:"b" 1 ] [ C.Source.Arguments 1 ]
      in
      C.Staging.prepare source [ C.Staging.Labelled ("typo", C.Runtime.int 3) ]
      |> reject)

let default_parameter ~capture ~parameter =
  C.Source.default ~runtime_parameter:(identity 1002)
    ~source_binder:(identity 2) ~expression:(identity 9500)
    ~capture_dependencies:[ capture.C.Source.identity ]
    ~parameter_dependencies:[ identity 1 ]

let optional_case ~present =
  let capture = intern ~mutable_:true 91 in
  let cell = C.Runtime.cell capture.identity (C.Runtime.int 10) in
  let offset = ref 0 in
  let default_activations = ref 0 in
  let body_activations = ref 0 in
  let engine =
    {
      C.Runtime.execute =
        (fun execution ->
          incr body_activations;
          let operands = C.Runtime.execution_arguments execution in
          offset := !offset + List.fold_left ( + ) 0 (vector_ints operands);
          Ok (C.Runtime.int !offset));
      activate_default =
        (fun execution ->
          incr default_activations;
          let value =
            get (C.Runtime.default_binding execution capture.identity)
          in
          let cell_value =
            match value with
            | C.Runtime.Cell_value cell -> cell
            | _ -> fail "default capture not shared cell"
          in
          let updated = integer (C.Runtime.read_cell cell_value) + 2 in
          C.Runtime.write_cell cell_value (C.Runtime.int updated);
          get (C.Runtime.default_binding execution (identity 1)) |> integer
          |> fun earlier -> Ok (C.Runtime.int (earlier + updated)));
    }
  in
  let first = plain 1 in
  let default = default_parameter ~capture ~parameter:first in
  let optional = optional ~default ~name:"increment" 2 in
  let finish = labelled ~name:"finish" 3 in
  let callable =
    get
      (C.Runtime.make
         ~captures:[ C.Runtime.mutable_capture cell ]
         ~engine
         (authority ~captures:[ capture ] ~name:"optional"
            [ first; optional; finish ]
            [ C.Source.Arguments 3 ]))
  in
  let arguments =
    [
      C.Staging.Positional (C.Runtime.int 3);
      C.Staging.Labelled ("finish", C.Runtime.int 5);
    ]
    @
    if present then [ C.Staging.Optional ("increment", Some (C.Runtime.int 8)) ]
    else [ C.Staging.Optional ("increment", None) ]
  in
  let result =
    C.Staging.prepare callable arguments
    |> get |> C.Staging.apply |> get |> expect_final
  in
  if present then (
    expect_int 16 result;
    check
      (integer (C.Runtime.read_cell cell) = 10)
      "present optional evaluated default");
  if not present then (
    expect_int 23 result;
    check
      (integer (C.Runtime.read_cell cell) = 12)
      "default did not observe mutable capture");
  check
    (!default_activations = if present then 0 else 1)
    "default did not activate exactly once";
  check (!body_activations = 1) "body did not execute exactly once";
  ignore engine

let optionals () =
  record "optional present body without default activation" (fun () ->
      optional_case ~present:true);
  record "optional omitted activates default and observes mutable capture"
    (fun () -> optional_case ~present:false);
  record "omission before ordinary completion refused" (fun () ->
      let parameter = plain 1 in
      let default =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression:(identity 9500)
          ~capture_dependencies:[] ~parameter_dependencies:[]
      in
      let source =
        fresh ~name:"optional-order"
          [ parameter; optional ~default ~name:"extra" 2; plain 3 ]
          [ C.Source.Arguments 3 ]
      in
      C.Staging.prepare source
        [
          C.Staging.Optional ("extra", None);
          C.Staging.Positional (C.Runtime.int 1);
        ]
      |> reject);
  record "default without typed engine rejected rather than None" (fun () ->
      let default =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression:(identity 9500)
          ~capture_dependencies:[] ~parameter_dependencies:[]
      in
      let source =
        fresh ~engine:silent ~name:"missing-default"
          [ optional ~default ~name:"extra" 2 ]
          [ C.Source.Arguments 1 ]
      in
      C.Staging.prepare source [ C.Staging.Optional ("extra", None) ] |> reject);
  record "optional default identities must match exact declaration" (fun () ->
      let parameter = plain 1 in
      let default =
        C.Source.default ~runtime_parameter:(identity 9999)
          ~source_binder:(identity 2) ~expression:(identity 9500)
          ~capture_dependencies:[]
          ~parameter_dependencies:[ identity 1 ]
      in
      let optional_parameter = optional ~default ~name:"increment" 2 in
      C.Source.make ~owner ~declaration:(identity 9601) ~captures:[]
        ~parameters:[ parameter; optional_parameter ]
        ~stages:[ C.Source.Arguments 2 ]
      |> reject);
  record "optional default cannot depend on a later source binder" (fun () ->
      let parameter = plain 1 in
      let default =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression:(identity 9500)
          ~capture_dependencies:[]
          ~parameter_dependencies:[ identity 3 ]
      in
      let optional_parameter = optional ~default ~name:"increment" 2 in
      C.Source.make ~owner ~declaration:(identity 9602) ~captures:[]
        ~parameters:[ parameter; optional_parameter; plain 3 ]
        ~stages:[ C.Source.Arguments 3 ]
      |> reject);
  record "raw optional absent is not a typed preapplied argument" (fun () ->
      let source =
        fresh
          ~engine:
            (engine (fun execution ->
                 match
                   C.Vector.get (C.Runtime.execution_arguments execution) 0
                 with
                 | Ok value -> Ok value
                 | Error message -> Error message))
          ~name:"option-erasure"
          [ optional ~name:"extra" 2 ]
          [ C.Source.Arguments 1 ]
      in
      let awaiting =
        C.Staging.prepare source [] |> get |> C.Staging.apply |> get |> residual
      in
      check
        (C.Runtime.supplied_count awaiting = 0)
        "absence was guessed from a missing label";
      C.Staging.prepare awaiting [ C.Staging.Optional ("extra", None) ]
      |> get |> C.Staging.apply |> get |> expect_final
      |> function
      | C.Runtime.Optional_none -> ()
      | _ -> fail "erased optional absence not represented");
  record "optional without default preserves Some in the body" (fun () ->
      let inspect =
        engine (fun execution ->
            match
              C.Vector.to_list (C.Runtime.execution_arguments execution)
            with
            | [ C.Runtime.Optional_some payload ] -> Ok payload
            | _ -> Error "optional without a default lost its presence marker")
      in
      let source =
        fresh ~engine:inspect ~name:"option-present"
          [ optional ~name:"extra" 2 ]
          [ C.Source.Arguments 1 ]
      in
      C.Staging.prepare source
        [ C.Staging.Optional ("extra", Some (C.Runtime.int 7)) ]
      |> get |> C.Staging.apply |> get |> expect_final |> expect_int 7)

let zero_and_mutation () =
  record "administrative zero versus source unit" (fun () ->
      let activations = ref 0 in
      let rec zero : C.Runtime.engine =
        {
          execute =
            (fun execution ->
              incr activations;
              if
                C.Source.stages_after
                  (C.Runtime.authority (C.Runtime.execution_self execution))
                  (C.Runtime.execution_stage_index execution)
                = []
              then Ok (C.Runtime.int !activations)
              else
                C.Runtime.enter_stage execution
                  ~next_stage:
                    (C.Runtime.authority (C.Runtime.execution_self execution))
                  ~engine:zero
                |> function
                | Ok callable -> Ok (C.Runtime.callable_value callable)
                | Error message -> Error message);
          activate_default = no_default;
        }
      in
      let callable =
        fresh ~engine:zero ~name:"zero"
          [ C.Source.unit_parameter () ]
          [ C.Source.Administrative_zero; C.Source.Unit_activation ]
      in
      let after_zero = get (apply callable []) |> residual in
      check
        ((C.Runtime.argument_root after_zero).root_count = 0)
        "zero root has fake occupancy";
      check
        (!activations = 1 && C.Runtime.stage_index after_zero = 1)
        "wrong zero activation";
      apply after_zero [ C.Runtime.unit ] |> get |> expect_final |> expect_int 2);
  record "single source closure sees mutable arguments and capture" (fun () ->
      let specification = intern ~mutable_:true 100 in
      let capture = C.Runtime.cell (identity 100) (C.Runtime.int 1) in
      let rec engine : C.Runtime.engine =
        {
          execute =
            (fun execution ->
              let arguments =
                vector_ints (C.Runtime.execution_arguments execution)
              in
              match
                C.Source.stages_after
                  (C.Runtime.authority (C.Runtime.execution_self execution))
                  (C.Runtime.execution_stage_index execution)
              with
              | [] ->
                  get
                    (C.Runtime.write_capture
                       (C.Runtime.execution_self execution)
                       (identity 100)
                       (C.Runtime.int (List.hd arguments + 1)))
                  |> fun () ->
                  Ok
                    (get
                       (C.Runtime.read_capture
                          (C.Runtime.execution_self execution)
                          (identity 100)))
              | _ ->
                  C.Runtime.enter_stage execution
                    ~next_stage:
                      (C.Runtime.authority (C.Runtime.execution_self execution))
                    ~engine
                  |> fun result ->
                  get result |> C.Runtime.callable_value |> fun value ->
                  Ok value);
          activate_default = no_default;
        }
      in
      let callable =
        get
          (C.Runtime.make
             ~captures:[ C.Runtime.mutable_capture capture ]
             ~engine
             (authority ~captures:[ specification ] ~name:"mutable"
                [ plain 101; plain 102 ]
                [ C.Source.Arguments 1; C.Source.Arguments 1 ]))
      in
      let partial = get (apply callable [ C.Runtime.int 40 ]) |> residual in
      apply partial [ C.Runtime.int 2 ] |> get |> expect_final |> expect_int 3);
  record "immutable capture mutation refusal" (fun () ->
      let specification = intern 105 in
      let source =
        authority ~captures:[ specification ] ~name:"immutable"
          [ plain 101 ]
          [ C.Source.Arguments 1 ]
      in
      let callable =
        get
          (C.Runtime.make
             ~captures:
               [ C.Runtime.immutable_capture (identity 105) (C.Runtime.int 1) ]
             ~engine:silent source)
      in
      C.Runtime.write_capture callable (identity 105) (C.Runtime.int 2)
      |> reject);
  record "mutable declaration with immutable storage refusal" (fun () ->
      let specification = intern ~mutable_:true 106 in
      C.Runtime.make
        ~captures:
          [ C.Runtime.immutable_capture (identity 106) (C.Runtime.int 1) ]
        ~engine:silent
        (authority ~captures:[ specification ] ~name:"mutable"
           [ plain 101 ]
           [ C.Source.Arguments 1 ])
      |> reject);
  record "immutable declaration with mutable storage refusal" (fun () ->
      let specification = intern 107 in
      let capture =
        C.Runtime.mutable_capture
          (C.Runtime.cell (identity 107) (C.Runtime.int 1))
      in
      C.Runtime.make ~captures:[ capture ] ~engine:silent
        (authority ~captures:[ specification ] ~name:"immutable-storage"
           [ plain 101 ]
           [ C.Source.Arguments 1 ])
      |> reject);
  record "missing capture failure not silent unit" (fun () ->
      let callable =
        fresh ~engine:silent ~name:"no-capture"
          [ plain 101 ]
          [ C.Source.Arguments 1 ]
      in
      C.Runtime.read_capture callable (identity 98765) |> reject);
  record "argument cell shares observation without fabricated root value"
    (fun () ->
      let cell = C.Runtime.cell (identity 111) (C.Runtime.int 1) in
      let source =
        fresh
          ~engine:
            (engine (fun execution ->
                 match
                   C.Vector.get (C.Runtime.execution_arguments execution) 0
                 with
                 | Ok (C.Runtime.Cell_value cell) ->
                     C.Runtime.write_cell cell (C.Runtime.int 8);
                     Ok (C.Runtime.int 8)
                 | _ -> Error "argument cell not preserved"))
          ~name:"argument-cell"
          [ plain 111 ]
          [ C.Source.Arguments 1 ]
      in
      apply source [ C.Runtime.cell_value cell ]
      |> get |> expect_final |> expect_int 8;
      check
        (integer (C.Runtime.read_cell cell) = 8)
        "argument mutation not shared")

let optional_default_bindings () =
  record
    "optional explicit absent cannot coexist with presence or duplicate labels"
    (fun () ->
      let callable =
        fresh
          ~engine:
            (engine (fun execution ->
                 match
                   C.Vector.to_list (C.Runtime.execution_arguments execution)
                 with
                 | [ C.Runtime.Int 3; C.Runtime.Optional_none ] ->
                     Ok (C.Runtime.int 3)
                 | _ ->
                     Error
                       "explicit omission changed position or stopped being \
                        None"))
          ~name:"extra-call"
          [ plain 1; optional ~name:"extra" 2 ]
          [ C.Source.Arguments 2 ]
      in
      C.Staging.prepare callable [ C.Staging.Optional ("increment", None) ]
      |> reject;
      C.Staging.prepare callable
        [
          C.Staging.Positional (C.Runtime.int 3);
          C.Staging.Optional ("extra", Some (C.Runtime.int 2));
          C.Staging.Optional ("extra", None);
        ]
      |> reject;
      let result =
        C.Staging.prepare callable
          [
            C.Staging.Optional ("extra", None);
            C.Staging.Positional (C.Runtime.int 3);
          ]
        |> get |> C.Staging.apply |> get |> expect_final
      in
      expect_int 3 result);
  record "duplicate omission labels do not exhaust another source argument"
    (fun () ->
      let callable =
        fresh
          ~engine:
            (engine (fun execution ->
                 match
                   C.Vector.to_list (C.Runtime.execution_arguments execution)
                 with
                 | [ C.Runtime.Int 1; C.Runtime.Int 2; C.Runtime.Optional_none ]
                   ->
                     Ok (C.Runtime.int 3)
                 | _ ->
                     Error
                       "one omission filled, consumed, or reordered an \
                        ordinary argument"))
          ~name:"one-pass"
          [ plain 1; plain 2; optional ~name:"extra" 3 ]
          [ C.Source.Arguments 3 ]
      in
      C.Staging.prepare callable
        [
          C.Staging.Optional ("extra", None);
          C.Staging.Optional ("extra", None);
          C.Staging.Positional (C.Runtime.int 1);
          C.Staging.Positional (C.Runtime.int 2);
        ]
      |> reject;
      C.Staging.prepare callable
        [
          C.Staging.Optional ("extra", None);
          C.Staging.Positional (C.Runtime.int 1);
          C.Staging.Positional (C.Runtime.int 2);
        ]
      |> get |> C.Staging.apply |> get |> expect_final |> expect_int 3);
  record "later optional stage does not inherit earlier explicit absence"
    (fun () ->
      let rec engine =
        {
          C.Runtime.execute =
            (fun execution ->
              match
                C.Source.stages_after
                  (C.Runtime.authority (C.Runtime.execution_self execution))
                  (C.Runtime.execution_stage_index execution)
              with
              | [] -> (
                  match
                    C.Vector.to_list (C.Runtime.execution_arguments execution)
                  with
                  | [ C.Runtime.Int 5; C.Runtime.Optional_none ] ->
                      Ok (C.Runtime.int 5)
                  | [
                   C.Runtime.Int 5; C.Runtime.Optional_some (C.Runtime.Int 7);
                  ] ->
                      Ok (C.Runtime.int 12)
                  | _ ->
                      Error
                        "later optional inherited a value or marker from the \
                         previous stage")
              | _ ->
                  (match
                     C.Vector.to_list (C.Runtime.execution_arguments execution)
                   with
                  | [ C.Runtime.Int 3; C.Runtime.Optional_none ] -> ()
                  | _ -> fail "first-stage absence was not preserved exactly");
                  get
                    (C.Runtime.enter_stage execution
                       ~next_stage:
                         (C.Runtime.authority
                            (C.Runtime.execution_self execution))
                       ~engine)
                  |> C.Runtime.callable_value
                  |> fun value -> Ok value);
          activate_default = (fun _ -> Error "later optional has no default");
        }
      in
      let callable =
        fresh ~engine ~name:"stage-own-optionals"
          [
            plain 1; optional ~name:"flag" 2; plain 3; optional ~name:"other" 4;
          ]
          [ C.Source.Arguments 2; C.Source.Arguments 2 ]
      in
      let result =
        C.Staging.prepare callable
          [
            C.Staging.Positional (C.Runtime.int 3);
            C.Staging.Optional ("flag", None);
          ]
        |> get |> C.Staging.apply |> get |> residual
      in
      check
        (C.Runtime.stage_index result = 1
        && C.Runtime.supplied_count result = 0
        &&
        match C.Vector.to_list (C.Runtime.pending result) with
        | [ C.Runtime.Pending; C.Runtime.Pending ] -> true
        | _ -> false)
        "later stage inherited an earlier optional omission or argument";
      let still_pending =
        C.Staging.prepare result [] |> get |> C.Staging.apply |> get |> residual
      in
      check
        (C.Runtime.supplied_count still_pending = 0)
        "empty application fabricated arguments";
      let waiting_for_other =
        C.Staging.prepare still_pending
          [ C.Staging.Positional (C.Runtime.int 5) ]
        |> get |> C.Staging.apply |> get |> residual
      in
      check
        (C.Runtime.supplied_count waiting_for_other = 1)
        "a missing label became an omission";
      C.Staging.prepare waiting_for_other [ C.Staging.Optional ("other", None) ]
      |> get |> C.Staging.apply |> get |> expect_final |> expect_int 5;
      let result =
        C.Staging.prepare result
          [
            C.Staging.Positional (C.Runtime.int 5);
            C.Staging.Optional ("other", Some (C.Runtime.int 7));
          ]
        |> get |> C.Staging.apply |> get |> expect_final
      in
      expect_int 12 result)

let continuations () =
  record "returned continuation cannot counterfeit declaration authority"
    (fun () ->
      let stages = [ C.Source.Arguments 4; C.Source.Arguments 13 ] in
      let intruder = fresh ~name:"intruder" seventeen stages in
      let advanced_intruder = apply intruder (ints 1 4) |> get |> residual in
      let victim =
        fresh ~name:"victim" seventeen stages
          ~engine:
            (engine (fun _ -> Ok (C.Runtime.callable_value advanced_intruder)))
      in
      apply victim (ints 1 4) |> reject);
  record "explicit next stage requires identical typed declaration" (fun () ->
      let other =
        fresh ~name:"other-authority" seventeen
          [ C.Source.Arguments 4; C.Source.Arguments 13 ]
      in
      let callbacks = ref 0 in
      let victim =
        fresh ~name:"source-authority" seventeen
          [ C.Source.Arguments 4; C.Source.Arguments 13 ]
          ~engine:
            (engine (fun execution ->
                 incr callbacks;
                 let enter next_stage =
                   C.Runtime.enter_stage execution ~next_stage
                     ~engine:staged_sum
                 in
                 enter (C.Runtime.authority other)
                 |> reject_with
                      "continuation authority differs from its typed \
                       declaration";
                 enter
                   (C.Runtime.authority (C.Runtime.execution_self execution))
                 |> Result.map C.Runtime.callable_value))
      in
      let next = apply victim (ints 1 4) |> get |> residual in
      check (!callbacks = 1) "missing stage callback";
      apply next (ints 5 17) |> get |> expect_int 153);
  record
    "stale parent and distinct invocation have separate continuation refusals"
    (fun () ->
      let replay = ref None and first = ref None in
      let rec engine =
        {
          C.Runtime.execute =
            (fun execution ->
              match !replay with
              | Some stale -> Ok (C.Runtime.callable_value stale)
              | None ->
                  let next =
                    get
                      (C.Runtime.enter_stage execution
                         ~next_stage:
                           (C.Runtime.authority
                              (C.Runtime.execution_self execution))
                         ~engine)
                  in
                  first := Some execution;
                  replay := Some next;
                  Ok (C.Runtime.callable_value next));
          activate_default = no_default;
        }
      in
      let entry =
        fresh ~engine ~name:"shared-entry"
          [ plain 1; plain 2 ]
          [ C.Source.Arguments 1; C.Source.Arguments 1 ]
      in
      let legitimate = apply entry [ C.Runtime.int 1 ] |> get |> residual in
      check
        (Option.get !replay == legitimate)
        "test did not retain the first exact continuation";
      apply entry [ C.Runtime.int 2 ]
      |> reject_with
           "returned continuation does not descend from the exact completed \
            stage execution";
      let fresh = get (C.Runtime.reenter_source (Option.get !first)) in
      apply fresh [ C.Runtime.int 2 ]
      |> reject_with
           "returned continuation does not belong to this exact source \
            invocation")

let recursion () =
  let engine : C.Runtime.engine =
    {
      execute =
        (fun execution ->
          let vector = C.Runtime.execution_arguments execution in
          let n = List.hd (vector_ints vector) in
          if n = 0 then Ok (C.Runtime.int 0)
          else if n = 1 then Ok (C.Runtime.int 1)
          else
            let entry = get (C.Runtime.reenter_source execution) in
            apply entry [ C.Runtime.int (n - 1) ] |> get |> expect_final
            |> fun result -> Ok (C.Runtime.int (integer result + 1)));
      activate_default = no_default;
    }
  in
  let callable =
    fresh ~engine ~name:"recurse" [ plain 1 ] [ C.Source.Arguments 1 ]
  in
  record "recursion and branches" (fun () ->
      List.iter
        (fun n ->
          apply callable [ C.Runtime.int n ]
          |> get |> expect_final |> expect_int n)
        [ 0; 1; 2; 17; 64 ]);
  record "recursion wrong arity and width" (fun () ->
      apply callable [ C.Runtime.int 1; C.Runtime.int 2 ] |> reject)

let provenance () =
  record "ordered logical slots preserve same-activation forwarding" (fun () ->
      let callable =
        fresh ~engine:silent ~name:"sealed-forward"
          [ plain 1; labelled ~name:"b" 2; plain 3 ]
          [ C.Source.Arguments 3 ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"sealed")
      in
      let operands =
        C.Staging.prepare callable
          [
            C.Staging.Positional (C.Runtime.int 1);
            C.Staging.Labelled ("b", C.Runtime.int 2);
          ]
        |> get |> C.Staging.operands
      in
      let reverse =
        match operands with
        | [ first; second ] -> [ second; first ]
        | _ -> assert false
      in
      let left = get (C.Emitter.invoke registration callable operands) in
      let right = get (C.Emitter.invoke registration callable reverse) in
      check
        (C.Emitter.equal registration left right = Ok true)
        "ordered copy changed sealed roots";
      check
        (C.Provenance.entry_root_consistent left.provenance
           (C.Runtime.authority callable))
        "sealed packet lost source roots";
      C.Emitter.forge_same_owner registration ~callable ~arguments:[]
      |> get |> ignore;
      let other =
        fresh ~engine:silent ~name:"sealed-forward"
          [ plain 1; labelled ~name:"b" 2; plain 3 ]
          [ C.Source.Arguments 3 ]
      in
      C.Emitter.forge_same_owner registration ~callable:other ~arguments:[]
      |> reject);
  record "equal literals in distinct activations are not closure reuse evidence"
    (fun () ->
      let source =
        authority ~name:"distinct-runs" [ plain 1 ] [ C.Source.Arguments 1 ]
      in
      let registration =
        get (C.Emitter.register_code source ~code_identity:"distinct-runs")
      in
      let make () = get (C.Runtime.make source ~captures:[] ~engine:silent) in
      let packet callable =
        get
          (C.Emitter.invoke registration callable
             (get (C.Runtime.positional_operands callable [ C.Runtime.int 7 ])))
      in
      check
        (C.Emitter.equal registration (packet (make ())) (packet (make ()))
        = Ok false)
        "separate activations were equated by an integer result");
  record "immutable tuple field routes change provenance independently"
    (fun () ->
      let callable =
        fresh ~engine:silent ~name:"tuple-routes"
          [ plain 1 ]
          [ C.Source.Arguments 1 ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"tuple-route")
      in
      let packet field =
        get
          (C.Emitter.forge_same_owner registration ~callable
             ~arguments:
               (get
                  (C.Runtime.positional_operands callable
                     [ C.Runtime.sub_path field (C.Runtime.int 7) ])))
      in
      check
        (C.Emitter.equal registration (packet 0) (packet 1) = Ok false)
        "distinct immutable projection routes were coalesced");
  record "rerunning a default cannot reproduce evaluated-default identity"
    (fun () ->
      let default =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression:(identity 9500)
          ~capture_dependencies:[] ~parameter_dependencies:[]
      in
      let engine =
        {
          C.Runtime.execute =
            (fun execution ->
              Ok
                (C.Runtime.int
                   (sum_values
                      (C.Vector.to_list
                         (C.Runtime.execution_arguments execution)))));
          activate_default = (fun _ -> Ok (C.Runtime.int 9));
        }
      in
      let callable =
        fresh ~engine ~name:"repeat-default"
          [ optional ~default ~name:"extra" 2 ]
          [ C.Source.Arguments 1 ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"repeat-default")
      in
      let packet () =
        C.Staging.prepare callable [ C.Staging.Optional ("extra", None) ]
        |> get
        |> C.Emitter.of_prepared registration
        |> get
      in
      let left = packet () and right = packet () in
      check
        (C.Emitter.equal registration left left = Ok true)
        "same default instance was not reflexive";
      check
        (C.Emitter.equal registration left right = Ok false)
        "two default activations were coalesced";
      let foreign_callable =
        fresh ~engine ~name:"foreign-default"
          [ optional ~name:"extra" 22 ]
          [ C.Source.Arguments 1 ]
      in
      let foreign =
        C.Staging.prepare foreign_callable
          [ C.Staging.Optional ("extra", Some (C.Runtime.int 9)) ]
        |> get |> C.Staging.operands
      in
      C.Emitter.forge_same_owner registration ~callable ~arguments:foreign
      |> reject);
  record
    "mutable cells retain aliasing while immutable capture snapshots stay \
     separate" (fun () ->
      let specification = intern ~mutable_:true 7101 in
      let source =
        authority ~captures:[ specification ] ~name:"same-cells"
          [ plain 1 ]
          [ C.Source.Arguments 1 ]
      in
      let registration =
        get (C.Emitter.register_code source ~code_identity:"same-cells")
      in
      let cell = C.Runtime.cell (identity 7101) (C.Runtime.int 2) in
      let make captures =
        get (C.Runtime.make source ~captures ~engine:silent)
      in
      let packet callable =
        get
          (C.Emitter.invoke registration callable
             (get (C.Runtime.positional_operands callable [])))
      in
      let shared = make [ C.Runtime.mutable_capture cell ] in
      check
        (C.Emitter.equal registration (packet shared) (packet shared) = Ok true)
        "same shared cell was not reflexive";
      let other = make [ C.Runtime.mutable_capture cell ] in
      check
        (C.Emitter.equal registration (packet shared) (packet other) = Ok false)
        "fresh activation masqueraded as shared activation";
      let immutable_source =
        authority ~captures:[ specification ] ~name:"immutable-source"
          [ plain 1 ]
          [ C.Source.Arguments 1 ]
      in
      C.Runtime.make immutable_source
        ~captures:
          [ C.Runtime.immutable_capture (identity 7101) (C.Runtime.int 2) ]
        ~engine:silent
      |> reject)

let declaration_boundaries () =
  record "ordinary one through seventeen argument boundaries retain exact slots"
    (fun () ->
      List.iter
        (fun width ->
          let parameters =
            List.init width (fun index -> plain (6000 + index))
          in
          let callable =
            fresh ~engine:sum ~name:"logical-width" parameters
              [ C.Source.Arguments width ]
          in
          let packet =
            get
              (C.Emitter.invoke
                 (get
                    (C.Emitter.register_code
                       (C.Runtime.authority callable)
                       ~code_identity:"boundary"))
                 callable [])
          in
          check
            (packet.argument_capacity = width
            && packet.argument_count = 0
            && C.Vector.count packet.arguments = width)
            "wrong source argument boundary")
        (List.init 17 (fun index -> index + 1)));
  record "logical width 17 does not truncate or permit positional label bypass"
    (fun () ->
      let parameters =
        [ plain 1 ]
        @ List.init 16 (fun index ->
            labelled ~name:("b" ^ string_of_int index) (20 + index))
      in
      let callable =
        fresh ~name:"wide-labelled" parameters [ C.Source.Arguments 17 ]
      in
      C.Staging.prepare callable
        (List.map (fun value -> C.Staging.Positional value) (ints 1 17))
      |> reject;
      C.Staging.prepare callable [ C.Staging.Positional (C.Runtime.int 1) ]
      |> get |> C.Staging.apply |> get |> residual
      |> fun partial ->
      check
        (C.Runtime.supplied_count partial = 1
        && C.Vector.count (C.Runtime.pending partial) = 17)
        "pending logical slot lost or fabricated an argument at wide boundary");
  record "empty stages and zero-width ordinary stages are not source arrows"
    (fun () ->
      C.Source.make ~owner ~declaration:(identity 20001) ~captures:[]
        ~parameters:[] ~stages:[]
      |> reject;
      C.Source.make ~owner ~declaration:(identity 20002) ~captures:[]
        ~parameters:[] ~stages:[ C.Source.Arguments 0 ]
      |> reject);
  record "source unit cannot masquerade as an ordinary runtime parameter"
    (fun () ->
      C.Source.make ~owner ~declaration:(identity 20003) ~captures:[]
        ~parameters:[ C.Source.unit_parameter () ]
        ~stages:[ C.Source.Arguments 1 ]
      |> reject);
  record "root forging cannot change argument or capture shapes" (fun () ->
      let callable =
        fresh ~engine:silent ~name:"root-width" seventeen
          [ C.Source.Arguments 17 ]
      in
      let authority = C.Runtime.authority callable in
      C.Runtime.check_extent authority ~stage:0 ~kind:`Arguments ~count:0
        (get (C.Vector.take (C.Runtime.pending callable) 16))
      |> reject;
      C.Runtime.check_extent authority ~stage:0 ~kind:`Captures ~count:1
        (C.Vector.of_list
           [ C.Runtime.immutable_capture (identity 91) (C.Runtime.int 0) ])
      |> reject;
      let capture = intern 91 in
      let captured =
        C.Runtime.authority
          (fresh ~captures:[ capture ] ~engine:silent ~name:"capture-root"
             [ plain 1 ]
             [ C.Source.Arguments 1 ])
      in
      C.Runtime.check_extent captured ~stage:0 ~kind:`Captures ~count:0
        C.Vector.empty
      |> reject;
      C.Runtime.check_extent captured ~stage:0 ~kind:`Captures ~count:1
        (C.Vector.of_list
           [ C.Runtime.immutable_capture (identity 91) (C.Runtime.int 0) ])
      |> get |> ignore);
  record "two identical omitted optional arguments are refused" (fun () ->
      let callable =
        fresh ~name:"duplicate-omission"
          [ optional ~name:"extra" 2 ]
          [ C.Source.Arguments 1 ]
      in
      C.Staging.prepare callable
        [
          C.Staging.Optional ("extra", None); C.Staging.Optional ("extra", None);
        ]
      |> reject);
  record "default dependencies are exact local duplicate-free identities"
    (fun () ->
      let capture = intern 91 in
      let declaration default =
        C.Source.make ~owner ~declaration:(identity 20901) ~captures:[ capture ]
          ~parameters:[ plain 1; optional ~default ~name:"extra" 2 ]
          ~stages:[ C.Source.Arguments 2 ]
      in
      let foreign_owner =
        get
          (C.Owner.of_typed_unit ~compilation_unit:"Foreign_default"
             ~typed_unit_evidence:"Typedtree@untrusted")
      in
      let foreign =
        get (C.Identity.of_typed_binder ~owner:foreign_owner ~stamp:9500)
      in
      let make ?(expression = identity 9500) ~captures ~parameters () =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression ~capture_dependencies:captures
          ~parameter_dependencies:parameters
      in
      declaration (make ~expression:foreign ~captures:[] ~parameters:[] ())
      |> reject;
      declaration (make ~captures:[ foreign ] ~parameters:[] ()) |> reject;
      declaration (make ~captures:[] ~parameters:[ foreign ] ()) |> reject;
      declaration
        (make ~captures:[ identity 91; identity 91 ] ~parameters:[] ())
      |> reject;
      declaration (make ~captures:[] ~parameters:[ identity 1; identity 1 ] ())
      |> reject;
      declaration (make ~captures:[ identity 91 ] ~parameters:[ identity 1 ] ())
      |> get |> ignore);
  record "default evaluation cannot resolve an undeclared dependency" (fun () ->
      let default =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression:(identity 9500)
          ~capture_dependencies:[]
          ~parameter_dependencies:[ identity 3 ]
      in
      let callbacks = ref 0 in
      let engine =
        {
          sum with
          activate_default =
            (fun execution ->
              incr callbacks;
              (* Both inputs are actually bound; only the second is declared. *)
              C.Runtime.default_binding execution (identity 1)
              |> reject_with
                   "identity is not a typed dependency of this default \
                    expression";
              C.Runtime.default_binding execution (identity 3));
        }
      in
      let callable =
        fresh ~engine ~name:"unlisted-default-dependency"
          [ plain 1; plain 3; optional ~default ~name:"extra" 2 ]
          [ C.Source.Arguments 3 ]
      in
      C.Staging.prepare callable
        [
          C.Staging.Positional (C.Runtime.int 8);
          C.Staging.Positional (C.Runtime.int 5);
          C.Staging.Optional ("extra", None);
        ]
      |> get |> C.Staging.apply |> get |> expect_int 18;
      check (!callbacks = 1) "missing default callback")

let sealed_omission use_default =
  let default =
    if not use_default then None
    else
      Some
        (C.Source.default ~runtime_parameter:(identity 1002)
           ~source_binder:(identity 2) ~expression:(identity 9500)
           ~capture_dependencies:[]
           ~parameter_dependencies:[ identity 1 ])
  in
  let calls = ref 0 and evaluations = ref 0 and saved = ref None in
  let active = ref None in
  let spent = "omission preparation has already been consumed" in
  let engine =
    {
      C.Runtime.execute =
        (fun execution ->
          incr calls;
          saved := Some execution;
          (* Bound the reentry probe even when the claim guard is deleted. *)
          if !calls = 1 then
            C.Staging.apply (Option.get !active) |> reject_with spent;
          match C.Vector.to_list (C.Runtime.execution_arguments execution) with
          | [ Int 5; Optional_none ] when not use_default ->
              Ok (C.Runtime.int 5)
          | [ Int 5; Int 9 ] when use_default -> Ok (C.Runtime.int 14)
          | _ -> Error "wrong omitted execution payload");
      activate_default =
        (fun execution ->
          incr evaluations;
          C.Runtime.default_binding execution (identity 1)
          |> get |> expect_int 5;
          Ok (C.Runtime.int 9));
    }
  in
  let entry =
    fresh ~engine ~name:"sealed-omission"
      [ plain 1; optional ?default ~name:"x" 2 ]
      [ C.Source.Arguments 2 ]
  in
  let registration =
    get
      (C.Emitter.register_code
         (C.Runtime.authority entry)
         ~code_identity:"sealed-omission")
  in
  let prepare callable =
    get
      (C.Staging.prepare callable
         [
           C.Staging.Positional (C.Runtime.int 5); C.Staging.Optional ("x", None);
         ])
  in
  let packet prepared =
    let p = get (C.Emitter.of_prepared registration prepared) in
    get (C.Emitter.validate registration p);
    p
  in
  let get_operand (p : C.Emitter.packet) =
    match get (C.Vector.get p.arguments 1) with
    | Bound op -> op
    | Pending -> fail "unbound omission"
  in
  let first = prepare entry in
  let p = packet first and copy = packet first in
  check (get (C.Emitter.equal registration p copy)) "preview changed a seal";
  let second = prepare entry in
  let q = packet second in
  check
    ((not (C.Provenance.same_activation p.provenance q.provenance))
    && (not (get (C.Emitter.equal registration p q)))
    && get_operand p != get_operand q)
    "separate omissions shared a frame or cell";
  (* Even when the prefix is literally shared, an omission cell itself cannot
     be borrowed from a second preparation. *)
  let partial =
    C.Staging.prepare entry [ C.Staging.Positional (C.Runtime.int 5) ]
    |> get |> C.Staging.apply |> get |> residual
  in
  let with_shared_prefix () =
    C.Staging.prepare partial [ C.Staging.Optional ("x", None) ]
    |> get |> packet
  in
  let target = with_shared_prefix () and donor = with_shared_prefix () in
  get (C.Emitter.validate_splice_for_test registration ~target ~donor ~index:0);
  C.Emitter.validate_splice_for_test registration ~target ~donor ~index:1
  |> reject_with "argument cells differ from their sealed activation";
  if use_default then begin
    let evaluation packet =
      match C.Runtime.operand_origin (get_operand packet) with
      | Default_activated value -> value
      | _ -> fail "missing evaluation stamp"
    in
    check
      (C.Runtime.same_default_evaluation (evaluation p) (evaluation copy)
      && not (C.Runtime.same_default_evaluation (evaluation p) (evaluation q)))
      "coalesced or lost evaluation stamps";
    let splice donor =
      C.Emitter.validate_splice_for_test registration ~target:p ~donor ~index:0
    in
    get (splice copy);
    (* Same declaration, width, count and literal, different bound operand. *)
    splice q
    |> reject_with "default snapshot differs from its activation prefix"
  end;
  let completed =
    "completed source stage cannot be replayed; use checked source reentry for \
     recursion"
  in
  let run prepared =
    let args = C.Staging.operands prepared in
    C.Emitter.invoke registration (C.Staging.callable prepared) args
    |> reject_with
         "an omission or evaluated default must travel with its sealed \
          preparation";
    active := Some prepared;
    C.Staging.apply prepared |> get
    |> expect_int (if use_default then 14 else 5);
    C.Staging.apply prepared |> reject_with spent;
    C.Emitter.of_prepared registration prepared |> reject_with spent;
    let execution = Option.get !saved in
    let self = C.Runtime.execution_self execution in
    check (C.Runtime.supplied_count self = 2) "did not retain saturated self";
    C.Staging.prepare self [] |> reject_with completed;
    C.Emitter.invoke registration self [] |> reject_with completed;
    C.Emitter.forge_same_owner registration ~callable:self ~arguments:[]
    |> reject_with completed;
    apply self [] |> reject_with completed;
    execution
  in
  let previous = run first in
  get (C.Emitter.validate registration p);
  let current = run second in
  check
    (C.Emitter.matches_execution_frame p previous
    && C.Emitter.matches_execution_frame q current
    && not (C.Emitter.matches_execution_frame p current))
    "omission preview did not reserve the matching execution frame";
  check
    ((C.Runtime.argument_root (C.Runtime.execution_self previous)).root_frame
   != (C.Runtime.argument_root (C.Runtime.execution_self current)).root_frame)
    "completed frames were reused";
  let reentry = get (C.Runtime.reenter_source current) in
  ignore (run (prepare reentry));
  check
    (!calls = 3 && !evaluations = if use_default then 5 else 0)
    "previews or rejected replays executed a callback"

let regressions () =
  record "checked absence reserves one frame and cannot be resealed" (fun () ->
      sealed_omission false);
  record
    "evaluated defaults reserve one frame and reject foreign prefix snapshots"
    (fun () -> sealed_omission true);
  record "zero-width completed frames are not entries even at zero occupancy"
    (fun () ->
      let check_stage parameters stage args =
        let saved = ref None in
        let engine =
          engine (fun execution ->
              saved := Some execution;
              Ok (C.Runtime.int 17))
        in
        let entry = fresh ~name:"zero-replay" ~engine parameters [ stage ] in
        let reg =
          get
            (C.Emitter.register_code
               (C.Runtime.authority entry)
               ~code_identity:"zero")
        in
        get (C.Emitter.invoke reg entry []) |> C.Emitter.validate reg |> get;
        apply entry args |> get |> expect_int 17;
        let execution = Option.get !saved in
        let self = C.Runtime.execution_self execution in
        let completed =
          "completed source stage cannot be replayed; use checked source \
           reentry for recursion"
        in
        C.Staging.prepare self [] |> reject_with completed;
        C.Emitter.invoke reg self [] |> reject_with completed;
        apply self args |> reject_with completed;
        apply (get (C.Runtime.reenter_source execution)) args
        |> get |> expect_int 17
      in
      check_stage
        [ C.Source.unit_parameter () ]
        C.Source.Unit_activation [ C.Runtime.unit ];
      check_stage [] C.Source.Administrative_zero []);
  record "failed omission bodies also consume their preparation" (fun () ->
      let calls = ref 0 in
      let entry =
        fresh
          ~engine:
            (engine (fun _ ->
                 incr calls;
                 Error "body failed"))
          ~name:"failed-body"
          [ optional ~name:"x" 2 ]
          [ C.Source.Arguments 1 ]
      in
      let prepared =
        get (C.Staging.prepare entry [ C.Staging.Optional ("x", None) ])
      in
      C.Staging.apply prepared |> reject_with "body failed";
      C.Staging.apply prepared
      |> reject_with "omission preparation has already been consumed";
      check (!calls = 1) "failed body executed twice");
  record "same frame and extent cannot substitute a sibling partial's storage"
    (fun () ->
      let entry =
        fresh ~name:"storage" [ plain 1; plain 2 ] [ C.Source.Arguments 2 ]
      in
      let branch () = apply entry [ C.Runtime.int 7 ] |> get |> residual in
      let left = branch () and right = branch () in
      let a = C.Runtime.argument_root left
      and b = C.Runtime.argument_root right in
      check
        (a.root_frame == b.root_frame
        && a.root_count = b.root_count
        && a.root_capacity = b.root_capacity
        && a.root_values != b.root_values)
        "test must isolate storage identity";
      get (C.Runtime.check_argument_root left a);
      get (C.Runtime.check_argument_root right b);
      C.Runtime.check_argument_root right a
      |> reject_with "root does not belong to this exact stage of the callable");
  record
    "Some projection routes survive equality but not execution or default reads"
    (fun () ->
      let default =
        C.Source.default ~runtime_parameter:(identity 1003)
          ~source_binder:(identity 3) ~expression:(identity 9500)
          ~capture_dependencies:[]
          ~parameter_dependencies:[ identity 1 ]
      in
      let read_some = function
        | C.Runtime.Optional_some x -> integer x
        | _ -> fail "lost Some"
      in
      let engine =
        {
          C.Runtime.execute =
            (fun execution ->
              match
                C.Vector.to_list (C.Runtime.execution_arguments execution)
              with
              | [ value; extra; prior ] ->
                  let number = read_some value in
                  expect_int number prior;
                  Ok (C.Runtime.int (number + integer extra))
              | _ -> fail "wrong optional shape");
          activate_default =
            (fun execution ->
              let value =
                get (C.Runtime.default_binding execution (identity 1))
              in
              Ok (C.Runtime.int (read_some value)));
        }
      in
      let entry =
        fresh ~engine ~name:"some-route"
          [
            optional ~name:"x" 1; plain 2; optional ~default ~name:"previous" 3;
          ]
          [ C.Source.Arguments 3 ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority entry)
             ~code_identity:"route")
      in
      let run value =
        let arguments =
          [
            C.Staging.Optional ("x", Some value);
            C.Staging.Positional (C.Runtime.int 2);
          ]
        in
        let prepared =
          get
            (C.Staging.prepare entry
               (arguments
               @ [ C.Staging.Optional ("previous", Some (C.Runtime.int 10)) ]))
        in
        let packet = get (C.Emitter.of_prepared registration prepared) in
        get (C.Emitter.validate registration packet);
        C.Staging.apply prepared |> get |> expect_int 12;
        C.Staging.prepare entry
          (arguments @ [ C.Staging.Optional ("previous", None) ])
        |> get |> C.Staging.apply |> get |> expect_int 12;
        packet
      in
      let literal = C.Runtime.int 10 in
      let project n = run (C.Runtime.sub_path n literal) in
      let route = project 1 in
      check
        (get (C.Emitter.equal registration route (project 1))
        && (not (get (C.Emitter.equal registration route (project 2))))
        && not (get (C.Emitter.equal registration route (run literal))))
        "optional projection provenance lost");
  record "same source direct and 16+1 calls preserve all 17 operand identities"
    (fun () ->
      let ordered =
        engine (fun execution ->
            if
              vector_ints (C.Runtime.execution_arguments execution)
              = List.init 17 succ
            then Ok (C.Runtime.int 153)
            else Error "physical argument order changed")
      in
      let source =
        fresh ~engine:ordered ~name:"ordered" seventeen
          [ C.Source.Arguments 17 ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority source)
             ~code_identity:"ordered")
      in
      let packet callable values =
        C.Runtime.positional_operands callable values
        |> get
        |> C.Emitter.invoke registration callable
        |> get
      in
      let direct = packet source (ints 1 17) in
      let partial = apply source (ints 1 16) |> get |> residual in
      let resumed = packet partial [ C.Runtime.int 17 ] in
      check
        (get (C.Emitter.equal registration direct resumed))
        "direct and resumed roots differ";
      check
        (not
           (get
              (C.Emitter.equal registration direct
                 (packet source (List.rev (ints 1 17))))))
        "swapping values changed no identity";
      apply source (ints 1 17) |> get |> expect_int 153;
      apply partial [ C.Runtime.int 17 ] |> get |> expect_int 153);
  record
    "same declaration and extent cannot transfer roots or operands between \
     frames" (fun () ->
      let source =
        authority ~name:"exact-frame" [ plain 1 ] [ C.Source.Arguments 1 ]
      in
      let make () = get (C.Runtime.make source ~captures:[] ~engine:sum) in
      let left = make () and right = make () in
      C.Runtime.check_argument_root left (C.Runtime.argument_root left) |> get;
      C.Runtime.check_argument_root right (C.Runtime.argument_root left)
      |> reject;
      C.Runtime.check_capture_root right (C.Runtime.capture_root left) |> reject;
      let registration =
        get (C.Emitter.register_code source ~code_identity:"frame")
      in
      let operands =
        get (C.Runtime.positional_operands left [ C.Runtime.int 8 ])
      in
      C.Emitter.invoke registration right operands |> reject;
      C.Emitter.invoke registration left (operands @ operands) |> reject;
      C.Source.stage source (-1) |> reject;
      C.Source.make ~owner ~declaration:(identity 9010) ~captures:[]
        ~parameters:[ plain 1 ]
        ~stages:[ C.Source.Arguments max_int ]
      |> reject);
  record
    "a unit stage has no packet fields and a fresh exact parent per invocation"
    (fun () ->
      let saved = ref None in
      let first =
        engine (fun execution ->
            match !saved with
            | Some stale -> Ok (C.Runtime.callable_value stale)
            | None ->
                let source =
                  C.Runtime.authority (C.Runtime.execution_self execution)
                in
                let next =
                  get
                    (C.Runtime.enter_stage execution ~next_stage:source
                       ~engine:silent)
                in
                saved := Some next;
                Ok (C.Runtime.callable_value next))
      in
      let callable =
        fresh ~engine:first ~name:"unit-prefix"
          [ C.Source.unit_parameter (); plain 1 ]
          [ C.Source.Unit_activation; C.Source.Arguments 1 ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"unit")
      in
      let packet target =
        let result = get (C.Emitter.invoke registration target []) in
        get (C.Emitter.validate registration result);
        result
      in
      let empty = packet callable in
      check
        (empty.argument_capacity = 0
        && empty.activation = C.Runtime.Zero_activation)
        "unit root padded";
      apply callable [] |> reject;
      let next = apply callable [ C.Runtime.unit ] |> get |> residual in
      let after = packet next in
      check
        (after.argument_capacity = 1
        && after.argument_count = 0
        && C.Vector.count (get (C.Vector.get after.argument_history 0)) = 0)
        "unit history shape";
      apply callable [ C.Runtime.unit ] |> reject);
  record "multiple defaults retain ordered bindings and earlier frame prefixes"
    (fun () ->
      let make_default n dependencies =
        C.Source.default
          ~runtime_parameter:(identity (1000 + n))
          ~source_binder:(identity n)
          ~expression:(identity (12000 + n))
          ~capture_dependencies:[]
          ~parameter_dependencies:(List.map identity dependencies)
      in
      let trace = ref [] in
      let rec engine =
        {
          C.Runtime.activate_default =
            (fun execution ->
              let binder = execution.default_description.source_binder.stamp in
              trace := binder :: !trace;
              let read n =
                get (C.Runtime.default_binding execution (identity n))
                |> integer
              in
              Ok
                (C.Runtime.int
                   (if binder = 3 then (10 * read 1) + read 2 else read 3 + 1)));
          execute =
            (fun execution ->
              let source =
                C.Runtime.authority (C.Runtime.execution_self execution)
              in
              if C.Runtime.execution_stage_index execution = 3 then
                Ok C.Runtime.unit
              else
                let next =
                  get
                    (C.Runtime.enter_stage execution ~next_stage:source ~engine)
                in
                Ok (C.Runtime.callable_value next));
        }
      in
      let callable =
        fresh ~name:"default-prefix" ~engine
          [
            plain 1;
            plain 2;
            optional ~default:(make_default 3 [ 1; 2 ]) ~name:"a" 3;
            optional ~default:(make_default 4 [ 3 ]) ~name:"b" 4;
            plain 5;
          ]
          [
            C.Source.Arguments 1;
            C.Source.Arguments 1;
            C.Source.Arguments 2;
            C.Source.Arguments 1;
          ]
      in
      let registration =
        get
          (C.Emitter.register_code
             (C.Runtime.authority callable)
             ~code_identity:"defaults")
      in
      let target =
        apply callable [ C.Runtime.int 2; C.Runtime.int 7 ] |> get |> residual
      in
      let prepared =
        get
          (C.Staging.prepare target
             [ C.Staging.Optional ("b", None); C.Staging.Optional ("a", None) ])
      in
      let packet = get (C.Emitter.of_prepared registration prepared) in
      get (C.Emitter.validate registration packet);
      check (!trace = [ 4; 3 ]) "default evaluation order";
      (match C.Vector.to_list packet.arguments with
      | [ C.Runtime.Bound first; C.Runtime.Bound second ] ->
          expect_int 27 (C.Runtime.operand_value first);
          expect_int 28 (C.Runtime.operand_value second)
      | _ -> fail "missing defaults");
      C.Emitter.invoke registration target (C.Staging.operands prepared)
      |> reject;
      let after = C.Staging.apply prepared |> get |> residual in
      get
        (C.Emitter.validate registration
           (get (C.Emitter.invoke registration after [])));
      check (!trace = [ 4; 3 ]) "validation re-evaluated a default");
  record
    "opaque values are not immutable reuse evidence even on the same packet"
    (fun () ->
      let source =
        authority ~name:"opaque"
          ~captures:[ intern 727 ]
          [ plain 1 ]
          [ C.Source.Arguments 1 ]
      in
      let registration =
        get (C.Emitter.register_code source ~code_identity:"opaque")
      in
      let opaque = C.Runtime.foreign_opaque "untrusted" in
      let test capture value =
        let callable =
          get
            (C.Runtime.make source
               ~captures:[ C.Runtime.immutable_capture (identity 727) capture ]
               ~engine:silent)
        in
        let arguments =
          get (C.Runtime.positional_operands callable [ value ])
        in
        let packet = get (C.Emitter.invoke registration callable arguments) in
        check
          (not (get (C.Emitter.equal registration packet packet)))
          "opaque value equated";
        C.Emitter.forge_same_owner registration ~callable ~arguments |> reject
      in
      test opaque C.Runtime.unit;
      test C.Runtime.unit (C.Runtime.optional_some opaque))

(* [enter_stage] creates an inert proposal, not an independently callable
   child. Exercise every public route without relying on an outer Error. *)
let unpublished = "continuation was not published by its parent"
let late = "continuation proposal requires a running parent callback"

let completed_self =
  "completed source stage cannot be replayed; use checked source reentry for \
   recursion"

let check_inert registration child =
  let open C in
  Runtime.as_callable (Runtime.callable_value child) |> reject_with unpublished;
  Runtime.positional_operands child [] |> reject_with unpublished;
  Runtime.check_capture_root child (Runtime.capture_root child)
  |> reject_with unpublished;
  Runtime.check_argument_root child (Runtime.argument_root child)
  |> reject_with unpublished;
  Runtime.read_capture child (identity 10) |> reject_with unpublished;
  Emitter.invoke registration child [] |> reject_with unpublished;
  apply child [] |> reject_with unpublished

let omission_parameter stamp name dependencies =
  let default =
    C.Source.default
      ~runtime_parameter:(identity (stamp + 1000))
      ~source_binder:(identity stamp)
      ~expression:(identity (12000 + stamp))
      ~capture_dependencies:[]
      ~parameter_dependencies:(List.map identity dependencies)
  in
  optional ~default ~name stamp

let check_default_handoff mode =
  let open C in
  let source =
    authority ~name:"two-omissions"
      ~captures:[ intern 10 ]
      [ omission_parameter 1 "x" []; omission_parameter 2 "y" [ 1 ] ]
      [ Source.Arguments 1; Source.Arguments 1 ]
  in
  let registration =
    get (Emitter.register_code source ~code_identity:"two-omissions")
  in
  let defaults = [| 0; 0 |] and bodies = [| 0; 0 |] in
  let parent = ref None and saved = ref None and other = ref None in
  let prepare_y child =
    Staging.prepare child [ Staging.Optional ("y", None) ]
  in
  let blocked child =
    check_inert registration child;
    prepare_y child |> reject_with unpublished
  in
  let rec callbacks : Runtime.engine =
    {
      activate_default =
        (fun activation ->
          let index = activation.default_stage_index in
          defaults.(index) <- defaults.(index) + 1;
          if index = 0 then Ok (Runtime.int 37)
          else (
            Runtime.default_binding activation (identity 1)
            |> get |> expect_int 37;
            Ok (Runtime.int 42)));
      execute =
        (fun execution ->
          let index = Runtime.execution_stage_index execution in
          bodies.(index) <- bodies.(index) + 1;
          if index = 1 then (
            check
              (vector_ints (Runtime.execution_arguments execution) = [ 42 ])
              "y payload";
            Ok (Runtime.int 42))
          else (
            parent := Some execution;
            let propose () =
              get
                (Runtime.enter_stage execution ~next_stage:source
                   ~engine:callbacks)
            in
            if mode = `Late then Error "x failed"
            else
              let child = propose () in
              saved := Some child;
              blocked child;
              let sibling = propose () in
              other := Some sibling;
              match mode with
              | `Success -> Ok (Runtime.callable_value child)
              | `Wrong -> Ok (Runtime.int 0)
              | `Raise -> raise Exit
              | `Early | `Late -> Error "x failed"));
    }
  in
  let entry =
    get
      (Runtime.make source ~engine:callbacks
         ~captures:[ Runtime.immutable_capture (identity 10) (Runtime.int 7) ])
  in
  let prepared = get (Staging.prepare entry [ Staging.Optional ("x", None) ]) in
  let original = get (Emitter.of_prepared registration prepared) in
  get (Emitter.validate registration original);
  (match (mode, Staging.apply prepared) with
  | `Success, Ok result ->
      let child = get (Runtime.as_callable result) in
      check (child == Option.get !saved) "published wrong sibling";
      Runtime.read_capture child (identity 10) |> get |> expect_int 7;
      for _ = 1 to 2 do
        let y = get (prepare_y child) in
        let packet = get (Emitter.of_prepared registration y) in
        get (Emitter.validate registration packet);
        check
          (get (Vector.get packet.argument_history 0) == original.arguments)
          "lost exact x snapshot";
        Staging.apply y |> get |> expect_int 42;
        Staging.apply y
        |> reject_with "omission preparation has already been consumed";
        get (Emitter.validate registration packet)
      done
  | (`Early | `Late), result -> reject_with "x failed" result
  | `Wrong, result ->
      reject_with "a declared continuation stage returned a non-callable result"
        result
  | exception Exit when mode = `Raise -> ()
  | _ -> fail "wrong parent result");
  let execution = Option.get !parent in
  Runtime.enter_stage execution ~next_stage:source ~engine:callbacks
  |> reject_with late;
  if mode <> `Success then (
    Runtime.reenter_source execution
    |> reject_with "cannot reenter a failed execution";
    Option.iter blocked !saved);
  Option.iter blocked !other;
  Staging.apply prepared
  |> reject_with "omission preparation has already been consumed";
  get (Emitter.validate registration original);
  let expected = if mode = `Success then [| 1; 2 |] else [| 1; 0 |] in
  check
    (defaults = expected && bodies = expected)
    "unexpected x/y callback counts"

(* A continuation can retain the first execution for fresh source calls,
   but the continuation's own engine must never become the source engine. *)
let check_fresh_reentry original =
  let open C in
  let fresh = get (Runtime.reenter_source original) in
  let self = Runtime.execution_self original in
  check
    (Runtime.stage_index fresh = 0
    && Runtime.supplied_count fresh = 0
    && Vector.count (Runtime.argument_history fresh) = 0
    && (Runtime.argument_root fresh).root_frame
       != (Runtime.argument_root self).root_frame)
    "source reentry recycled an execution";
  fresh

let recursive_admin_residual () =
  let open C in
  let source =
    authority ~name:"recursive-admin"
      [ plain 1; plain 2; plain 3 ]
      [ Source.Arguments 1; Source.Administrative_zero; Source.Arguments 2 ]
  in
  let reg =
    get (Emitter.register_code source ~code_identity:"recursive-admin")
  in
  let frames = ref [] and counts = Array.make 3 0 in
  let observe stage execution =
    check
      (Runtime.execution_stage_index execution = stage)
      "wrong recursive stage";
    counts.(stage) <- counts.(stage) + 1;
    check (counts.(stage) <= 5) "unbounded recursive handoff";
    let frame =
      (Runtime.argument_root (Runtime.execution_self execution)).root_frame
    in
    check (not (List.exists (( == ) frame) !frames)) "reused recursive frame";
    frames := frame :: !frames
  in
  let next execution run =
    Runtime.enter_stage execution ~next_stage:source ~engine:(engine run)
    |> Result.map Runtime.callable_value
  in
  let call entry n = get (apply entry [ Runtime.int n ]) |> residual in
  let execute parent =
    observe 0 parent;
    let n =
      get (Vector.get (Runtime.execution_arguments parent) 0) |> integer
    in
    next parent (fun admin ->
        observe 1 admin;
        let base =
          if n = 0 then 0
          else
            let child = call (check_fresh_reentry parent) (n - 1) in
            apply child [ Runtime.int 1; Runtime.int 0 ] |> get |> integer
        in
        next admin (fun result ->
            observe 2 result;
            let first = get (Vector.get (Runtime.execution_history result) 0) in
            check
              (vector_ints first = [ n ])
              "recursive history crossed invocations";
            let args = Vector.to_list (Runtime.execution_arguments result) in
            Ok (Runtime.int (base + sum_values args))))
  in
  let root = get (Runtime.make source ~engine:(engine execute) ~captures:[]) in
  let returned = call root 3 in
  let preview = get (Emitter.invoke reg returned []) in
  check
    (preview.argument_capacity = 2 && preview.argument_count = 0)
    "expected empty two-slot residual";
  let partial = call returned 4 in
  apply partial [ Runtime.int 5 ] |> get |> expect_int 12;
  apply partial [ Runtime.int 6 ] |> get |> expect_int 13;
  get (Emitter.validate reg preview);
  check
    (counts = [| 4; 4; 5 |] && List.length !frames = 13)
    "recursive callback counts"

let check_admin_handoff mode =
  let open C in
  let source =
    authority ~name:"handoff-zero"
      [ omission_parameter 1 "x" [] ]
      [ Source.Arguments 1; Source.Administrative_zero ]
  in
  let registration =
    get (Emitter.register_code source ~code_identity:"handoff-zero")
  in
  let defaults = ref 0 and parents = ref 0 and admins = ref 0 in
  let saved = ref None and proposal = ref None and completed = ref None in
  let rec callbacks : Runtime.engine =
    {
      activate_default =
        (fun _ ->
          incr defaults;
          Ok (Runtime.int 37));
      execute =
        (fun execution ->
          if Runtime.execution_stage_index execution = 0 then (
            incr parents;
            saved := Some execution;
            ignore (check_fresh_reentry execution);
            let child =
              get
                (Runtime.enter_stage execution ~next_stage:source
                   ~engine:callbacks)
            in
            proposal := Some child;
            (* This used to run the child before the implicit runtime transition. *)
            check_inert registration child;
            check (!admins = 0) "premature implicit execution";
            if mode = `Error then Error "failed before handoff"
            else Ok (Runtime.callable_value child))
          else (
            incr admins;
            if !admins > 1 then fail "repeated administrative child";
            check_inert registration (Option.get !proposal);
            let original = Option.get !saved in
            Runtime.enter_stage original ~next_stage:source ~engine:callbacks
            |> reject_with late;
            Runtime.reenter_source execution
            |> reject_with
                 "source reentry requires the original first-stage engine, not \
                  a later continuation";
            ignore (check_fresh_reentry original);
            let self = Runtime.execution_self execution in
            completed := Some self;
            check
              (Vector.count (Runtime.execution_arguments execution) = 0)
              "admin payload";
            get (Runtime.check_capture_root self (Runtime.capture_root self));
            match mode with
            | `Self -> Ok (Runtime.callable_value self)
            | `Child_error -> Error "admin failed"
            | `Child_raise -> raise Exit
            | `Success | `Error -> Ok (Runtime.int 42)));
    }
  in
  let entry = get (Runtime.make source ~engine:callbacks ~captures:[]) in
  let p = get (Staging.prepare entry [ Staging.Optional ("x", None) ]) in
  let packet = get (Emitter.of_prepared registration p) in
  get (Emitter.validate registration packet);
  (match Staging.apply p with
  | exception Exit when mode = `Child_raise -> ()
  | result -> (
      match mode with
      | `Success -> get result |> expect_int 42
      | `Error -> reject_with "failed before handoff" result
      | `Child_error -> reject_with "admin failed" result
      | `Child_raise -> fail "missing admin exception"
      | `Self -> reject_with completed_self result));
  let original = Option.get !saved in
  if mode = `Success then ignore (check_fresh_reentry original)
  else
    Runtime.reenter_source original
    |> reject_with "cannot reenter a failed execution";
  let child = Option.get !proposal in
  let history = get (Vector.get (Runtime.argument_history child) 0) in
  check
    (Runtime.current_stage child = Source.Administrative_zero
    && Vector.capacity (Runtime.pending child) = 0
    && history == packet.arguments
    && get (Vector.get history 0) == get (Vector.get packet.arguments 0))
    "test did not retain the exact spent slot on a zero-width child";
  check_inert registration child;
  Runtime.enter_stage (Option.get !saved) ~next_stage:source ~engine:callbacks
  |> reject_with late;
  Option.iter
    (fun self ->
      apply self [] |> reject_with completed_self;
      Emitter.invoke registration self [] |> reject_with completed_self)
    !completed;
  get (Emitter.validate registration packet);
  check
    (!parents = 1 && !defaults = 1 && !admins = if mode = `Error then 0 else 1)
    "admin counts"

(* Manufacture the stale value through a real successful handoff, not by
   allowing the current proposal to run. Both attempts share one invocation
   token, stage index and source. The exact refusal distinguishes these guards
   from the later stale-parent test. *)
let stale_child completed =
  let open C in
  let parameters, stage =
    if completed then ([ plain 1 ], Source.Administrative_zero)
    else ([ plain 1; plain 2; plain 3 ], Source.Arguments 2)
  in
  let source =
    authority ~name:"stale" parameters [ Source.Arguments 1; stage ]
  in
  let stale = ref None
  and parents = ref 0
  and children = ref 0
  and discarded = ref None in
  let child_engine =
    engine (fun execution ->
        incr children;
        if completed then stale := Some (Runtime.execution_self execution);
        Ok (Runtime.int 9))
  in
  let parent_engine =
    engine (fun execution ->
        incr parents;
        let child =
          get
            (Runtime.enter_stage execution ~next_stage:source
               ~engine:child_engine)
        in
        match !stale with
        | None -> Ok (Runtime.callable_value child)
        | Some previous ->
            discarded := Some child;
            Ok (Runtime.callable_value previous))
  in
  let entry = get (Runtime.make source ~engine:parent_engine ~captures:[]) in
  let first = get (apply entry [ Runtime.int 1 ]) in
  (if completed then expect_int 9 first
   else
     let partial =
       apply (residual first) [ Runtime.int 2 ] |> get |> residual
     in
     check (Runtime.supplied_count partial = 1) "expected occupied child";
     stale := Some partial);
  apply entry [ Runtime.int 1 ]
  |> reject_with
       (if completed then "returned continuation already executed"
        else
          "returned continuation already contains unobserved source arguments");
  apply (Option.get !discarded) [] |> reject_with unpublished;
  if not completed then
    for _ = 1 to 2 do
      apply (Option.get !stale) [ Runtime.int 3 ] |> get |> expect_int 9
    done;
  check
    (!parents = 2 && !children = if completed then 1 else 2)
    "stale target executed"

let explicit_frames () =
  let open C in
  let id = identity 10 and other = identity 11 in
  let capture = Runtime.cell id (Runtime.sub_path 1 (Runtime.int 3)) in
  let source =
    authority ~name:"frames"
      ~captures:[ intern ~mutable_:true 10; intern 11 ]
      [ plain 1 ]
      [ Source.Arguments 1 ]
  in
  let seen = ref [] in
  let callback =
    engine (fun execution ->
        let self = Runtime.execution_self execution in
        Runtime.positional_operands self [] |> reject_with completed_self;
        let root = Runtime.capture_root self in
        get (Runtime.check_capture_root self root);
        List.iter
          (fun (previous : Runtime.capture Runtime.root) ->
            check
              (previous.root_values == root.root_values
              && previous.root_frame != root.root_frame)
              "each body needs a fresh frame despite identical capture storage";
            Runtime.check_capture_root self previous
            |> reject_with
                 "root does not belong to this exact stage of the callable")
          !seen;
        seen := root :: !seen;
        Runtime.read_capture self id |> get |> expect_int 3;
        Runtime.read_capture self other |> get |> expect_int 4;
        (* Default lookup consumes capture_value, distinct from read_capture. *)
        Vector.get root.root_values 1
        |> get |> Runtime.capture_value |> expect_int 4;
        Ok (Runtime.int 7))
  in
  let entry =
    get
      (Runtime.make source
         ~captures:
           [
             Runtime.mutable_capture capture;
             Runtime.immutable_capture other
               (Runtime.sub_path 0 (Runtime.int 4));
           ]
         ~engine:callback)
  in
  seen := [ Runtime.capture_root entry ];
  let prepared =
    get (Staging.prepare entry [ Staging.Positional (Runtime.int 2) ])
  in
  for _ = 1 to 2 do
    Staging.apply prepared |> get |> expect_int 7
  done;
  check (List.length !seen = 3) "explicit body not reused twice"

let handoffs () =
  List.iter
    (fun (name, mode) -> record name (fun () -> check_default_handoff mode))
    [
      ("no late child on a failed parent", `Late);
      ( "retained proposal cannot seal packets or activate defaults after \
         failure",
        `Early );
      ("invalid callback result revokes all proposals", `Wrong);
      ("callback exception closes proposal window", `Raise);
      ("only the returned child receives reusable default authority", `Success);
    ];
  record "spent-slot zero-width child has no packet after failure" (fun () ->
      check_admin_handoff `Error);
  record "implicit admin runs once and allows fresh recursive residuals"
    (fun () ->
      check_admin_handoff `Success;
      recursive_admin_residual ());
  record "implicit administrative self is not a residual" (fun () ->
      check_admin_handoff `Self);
  record "admin error or exception closes original reentry and child" (fun () ->
      check_admin_handoff `Child_error;
      check_admin_handoff `Child_raise);
  record "stale completed zero-width child is rejected directly" (fun () ->
      stale_child true);
  record "occupied child rejected directly; original partial remains reusable"
    (fun () -> stale_child false);
  record "a returned independent administrative entry is explicit, not implicit"
    (fun () ->
      let calls = ref 0 in
      let admin =
        fresh
          ~engine:
            (engine (fun _ ->
                 incr calls;
                 Ok (C.Runtime.int !calls)))
          ~name:"explicit" []
          [ C.Source.Administrative_zero ]
      in
      let parent =
        fresh
          ~engine:(engine (fun _ -> Ok (C.Runtime.callable_value admin)))
          ~name:"factory"
          [ plain 1 ]
          [ C.Source.Arguments 1 ]
      in
      let child = apply parent [ C.Runtime.int 1 ] |> get |> residual in
      check (!calls = 0 && child == admin) "explicit entry executed implicitly";
      apply child [] |> get |> expect_int 1;
      apply child [] |> get |> expect_int 2);
  record "shared capture storage does not authorize an earlier frame"
    explicit_frames;
  record "omissions require saturation and exact declared captures" (fun () ->
      let default =
        C.Source.default ~runtime_parameter:(identity 1002)
          ~source_binder:(identity 2) ~expression:(identity 12002)
          ~capture_dependencies:[ identity 10 ]
          ~parameter_dependencies:[]
      in
      let n = ref 0 in
      let callbacks =
        {
          sum with
          activate_default =
            (fun activation ->
              incr n;
              C.Runtime.default_binding activation (identity 10)
              |> get |> expect_int 0;
              C.Runtime.default_binding activation (identity 11)
              |> reject_with
                   "identity is not a typed dependency of this default \
                    expression";
              Ok (C.Runtime.int 3));
        }
      in
      let entry =
        fresh
          ~captures:[ intern 10; intern 11 ]
          ~engine:callbacks ~name:"dependencies"
          [ plain 1; optional ~default ~name:"x" 2 ]
          [ C.Source.Arguments 2 ]
      in
      let omit = C.Staging.Optional ("x", None) in
      C.Staging.prepare entry [ omit ]
      |> reject_with
           "cannot activate an omission before all other arguments are resolved";
      check (!n = 0) "early default";
      C.Staging.prepare entry [ omit; C.Staging.Positional (C.Runtime.int 2) ]
      |> get |> C.Staging.apply |> get |> expect_int 5;
      check (!n = 1) "missing callback")

let () =
  record "private probe library checks layout"
    General_call_contract_probe.Layout_probe.checked_layout;
  regressions ();
  calls ();
  labels ();
  optionals ();
  optional_default_bindings ();
  zero_and_mutation ();
  continuations ();
  provenance ();
  recursion ();
  declaration_boundaries ();
  handoffs ();
  Printf.printf "checks=%d failures=%d host_model_only=true\n" !checks !failures;
  if !failures <> 0 then exit 1

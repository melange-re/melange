open Value_call_contract

let tests = ref 0
let check name condition = incr tests; if not condition then failwith name
let expect name refusal f =
  incr tests;
  match f () with
  | exception exn when exn = refusal -> ()
  | exception _ -> failwith (name ^ ": different refusal")
  | _ -> failwith (name ^ ": accepted")
let returned = function Ok v -> v | Error message -> failwith message
let scalar_is wanted value = as_int (returned value) = wanted
let call_at callable values = Callable.call callable (List.map int values)
let base_shape = {
  schema_version; source_labels = None; optional_defaults = 0;
  erased_optional_arguments = 0; erased_local_variables = 0;
  stages = [1]; free_variable_order = None; owner = "local-model-test";
  calling_mode = "fixture-only prevalidated local shape";
}
let rec sum_function widths total =
  match widths with
  | [] -> invalid_arg "sum_function: at least one stage"
  | width :: remaining ->
      Callable.of_observation (Typed_closure { base_shape with stages = widths })
        (fun args ->
          if List.length args <> width then Error "stage engine arity"
          else
            let sum = total + List.fold_left (fun n v -> n + as_int v) 0 args in
            match remaining with
            | [] -> Ok (int sum)
            | _ -> Ok (Callable.to_value (sum_function remaining sum)))
let sample_function = sum_function [2; 1] 0
let large_function = sum_function [17; 2; 1] 0
let generated n = List.init n (fun i -> int (i + 1))
let expect_error name predicate call =
  incr tests;
  match call with
  | Error message when predicate message -> ()
  | Error message -> failwith (name ^ ": wrong failure: " ^ message)
  | Ok _ -> failwith (name ^ ": accepted")
let guard = {
  descriptor_schema = 1; contract_version = 1;
  owner = "local-model-test"; generated_wasm_identity = "fixture-closure-layout";
}

let () =
  (* Pure host OCaml model only. None of these tests constructs Wasm. *)
  List.iter (fun n ->
      let data = block ~tag:7 (generated n) in
      check (Printf.sprintf "%d field layout" n)
        (length data = n &&
         List.for_all (fun i -> field data ~tag:7 ~index:i = int (i + 1))
           (List.init n Fun.id));
      let dynamic = array (generated n) in
      let descriptor = describe_array ~expected_version:1 dynamic in
      check "versioned dynamic array descriptor"
        (length dynamic = n && descriptor.length = n &&
         List.for_all (fun i -> checked_index ~expected_version:1 ~descriptor dynamic i = int (i + 1))
           (List.init n Fun.id)))
    [0; 1; 2; 16; 17; 18; 33; 64];
  let dynamic = array [int 1; int 2; int 3] in
  let mutable_index = ref 0 in
  ignore (index dynamic !mutable_index);
  mutable_index := 2;
  set_index dynamic !mutable_index (int 27);
  check "computed mutable index" (index dynamic 2 = int 27);
  check "array descriptor records actual length, not a declared type count"
    ((describe_array ~expected_version:1 dynamic).length = 3);
  expect "negative dynamic index" (Negative_index (-1)) (fun () -> index dynamic (-1));
  expect "computed array upper bound" (Out_of_bounds 3) (fun () -> index dynamic 3);
  expect "computed array mutation bound" (Out_of_bounds 3) (fun () -> set_index dynamic 3 (int 9));
  expect "wrong descriptor actual extent"
    (Mismatch "array schema/version/length does not match actual value")
    (fun () -> checked_index ~expected_version:1
        ~descriptor:{ descriptor_schema = 1; contract_version = 1; length = 17 } dynamic 0);
  expect "array contract version check"
    (Mismatch "array schema/version/length does not match actual value")
    (fun () -> checked_index ~expected_version:1
        ~descriptor:{ descriptor_schema = 1; contract_version = 2; length = 3 } dynamic 0);
  expect "unknown consumer descriptor version"
    (Unsupported_schema { expected = 1; actual = 2 })
    (fun () -> describe_array ~expected_version:2 dynamic);
  expect "unknown descriptor version constructor"
    (Unsupported_schema { expected = 1; actual = 0 }) (fun () -> array ~contract_version:0 []);
  expect "block cannot be an array descriptor" (Wrong_type "array descriptor")
    (fun () -> describe_array ~expected_version:1 (block ~tag:0 []));
  expect "block cannot be dynamic array" (Wrong_type "array descriptor")
    (fun () -> index (block ~tag:0 []) 0);

  let record = block ~tag:2 (generated 17) and changed = mutable_block ~tag:2 (generated 17) in
  expect "raw tag does not select field layout" (Wrong_type "block tag")
    (fun () -> field (block ~tag:1 [int 0]) ~tag:0 ~index:0);
  expect "zero field bound" (Out_of_bounds 0) (fun () -> field (block ~tag:0 []) ~tag:0 ~index:0);
  expect "computed block negative index" (Negative_index (-1))
    (fun () -> field record ~tag:2 ~index:(-1));
  expect "computed immutable block bound" (Out_of_bounds 17) (fun () -> field record ~tag:2 ~index:17);
  expect "computed mutable block bound" (Out_of_bounds 17) (fun () -> field changed ~tag:2 ~index:17);
  set_field changed ~tag:2 ~index:16 (int 27);
  check "mutable final payload" (length changed = 17 && field changed ~tag:2 ~index:16 = int 27);
  check "immutable record unaffected" (field record ~tag:2 ~index:16 = int 17);
  expect "immutable record mutation" (Wrong_type "immutable block")
    (fun () -> set_field record ~tag:2 ~index:0 (int 5));
  let memory = cell (int 12) in
  write_cell memory (int 24);
  check "mutable cell identity" (read_cell memory = int 24);
  expect "wrong cell read" (Wrong_type "cell") (fun () -> read_cell (int 24));
  check "scalar projections" (as_bool (bool true) && as_int (int 42) = 42 &&
                              match string "\000\255" with _ -> true);
  expect "wrong scalar projection" (Wrong_type "int") (fun () -> as_int (bool false));
  expect "wrong bool projection" (Wrong_type "bool") (fun () -> as_bool (int 0));
  let first, second = opaque ~name:"source-token", opaque ~name:"source-token" in
  check "distinct opaque identities by allocation" (first != second);

  let typed_handle = sum_function [1] 0 in
  expect "ordinary scalar rejected as callable" (Wrong_type "callable handle")
    (fun () -> as_callable (int 1));
  expect "array does not acquire callable identity" (Wrong_type "callable handle")
    (fun () -> as_callable (array [Callable.to_value typed_handle]));
  expect "raw block tag cannot create callability" (Wrong_type "callable handle")
    (fun () -> as_callable (block ~tag:4 [Callable.to_value typed_handle]));
  let invoke_function = Callable.of_observation
      (Typed_closure { base_shape with stages = [2] }) (function
            | [function_value; argument] -> Callable.call (as_callable function_value) [argument]
            | _ -> Error "apply-function arguments") in
  check "typed callable passed as an ordinary value"
    (scalar_is 42 (Callable.call invoke_function [Callable.to_value (sum_function [1] 40); int 2]));

  check "full function shape" (Callable.stages sample_function = [2; 1]);
  let partial = as_callable (returned (call_at sample_function [10])) in
  check "partial removes only allocated stage"
    (Callable.stages sample_function = [2; 1] && Callable.stages partial = [1; 1]);
  check "full path including supplied remaining arguments" (scalar_is 33 (call_at partial [11; 12]));
  check "complete full allocation" (scalar_is 6 (call_at sample_function [1; 2; 3]));
  let next = as_callable (returned (call_at sample_function [1; 2])) in
  check "allocated first stage returns remaining callable" (Callable.stages next = [1]);
  check "complete remaining stage" (scalar_is 6 (call_at next [3]));
  let second = as_callable (returned (call_at partial [11])) in
  check "chained partial cannot mutate original" (Callable.stages partial = [1; 1]);
  check "chained partial complete" (scalar_is 33 (Callable.call second [int 12]));
  check "partial after partial" (scalar_is 6 (call_at sample_function [1] |> returned |> as_callable
                                             |> fun f -> call_at f [2; 3]));
  check "17 and 20 arguments across three stages"
    (scalar_is 210 (call_at large_function (List.init 20 (fun i -> i + 1))));
  let zero = sum_function [0; 1] 71 in
  let zero_next = as_callable (returned (Callable.call zero [])) in
  check "zero-stage activation does not lose result callable" (Callable.stages zero_next = [1]);
  check "zero-stage argument completed separately" (scalar_is 80 (Callable.call zero [int 9]));
  let empty_stage = Callable.of_observation (Typed_closure { base_shape with stages = [] })
      (function [] -> Ok (Callable.to_value typed_handle) | _ -> Error "zero arguments") in
  check "empty vector terminal returns another typed callable"
    (scalar_is 14 (Callable.call empty_stage [int 14]));
  expect_error "overapplication to ordinary result" (fun _ -> true) (call_at typed_handle [1; 2]);
  let bad_stage = Callable.of_observation (Typed_closure { base_shape with stages = [1; 1] })
      (fun _ -> Ok (int 0)) in
  expect_error "rest stages need callable result" (String.equal "stage boundary requires a typed next callable")
    (Callable.call bad_stage [int 1]);
  let wrong_stage = Callable.of_observation (Typed_closure { base_shape with stages = [1; 2] })
      (fun _ -> Ok (Callable.to_value typed_handle)) in
  expect_error "result callable layout checked" (String.equal "stage boundary requires a typed next callable")
    (Callable.call wrong_stage [int 1]);
  expect_error "engine refusal retained" (String.equal "engine refusal")
    (Callable.call (Callable.of_observation (Typed_closure base_shape)
                      (fun _ -> Error "engine refusal")) [int 1]);

  let ordered = Callable.of_observation (Typed_closure { base_shape with stages = [2] })
      (function [left; right] -> Ok (int ((10 * as_int left) + as_int right)) | _ -> Error "order") in
  check "argument order is positional, including partial application" (scalar_is 47 (call_at ordered [4; 7]) &&
      scalar_is 47 (Callable.call ordered [int 4] |> returned |> as_callable |> fun p -> Callable.call p [int 7]));
  expect_error "extra arguments still require matching next staged result"
    (String.equal "stage boundary requires a typed next callable")
    (Callable.call wrong_stage [int 1; int 2]);

  expect "unknown callable refused" Unknown_callability
    (fun () -> Callable.of_observation Unknown_observation (fun _ -> Ok (int 0)));
  expect "unknown guarded callable refused" Unknown_callability
    (fun () -> Callable.of_guarded_ml_closure Unknown_observation guard (fun _ -> Ok (int 0)));
  let guarded = Callable.of_guarded_ml_closure
      (Typed_closure { base_shape with source_labels = Some [Labelled "x"] }) guard
      (function [argument] -> Ok argument | _ -> Error "shape") in
  check "explicit guarded model identity with source-labelled metadata"
    (scalar_is 33 (Callable.call guarded [int 33]));
  expect "unresolved generated Wasm identity refused" Unresolved_guard
    (fun () -> Callable.of_guarded_ml_closure (Typed_closure base_shape)
        { guard with generated_wasm_identity = "" } (fun _ -> Ok (int 0)));
  expect "owner mismatch refused" (Mismatch "typed descriptor owner and guarded identity differ")
    (fun () -> Callable.of_guarded_ml_closure (Typed_closure base_shape)
        { guard with owner = "foreign" } (fun _ -> Ok (int 0)));
  expect "guard descriptor schema rejected" (Unsupported_schema { expected = 1; actual = 2 })
    (fun () -> Callable.of_guarded_ml_closure (Typed_closure base_shape)
        { guard with descriptor_schema = 2; contract_version = 2 } (fun _ -> Ok (int 0)));
  expect "old schema rejection" (Unsupported_schema { expected = 1; actual = 0 })
    (fun () -> Callable.of_observation (Typed_closure { base_shape with schema_version = 0 }) (fun _ -> Ok (int 0)));
  expect "unknown schema rejection" (Unsupported_schema { expected = 1; actual = 2 })
    (fun () -> Callable.of_observation (Typed_closure { base_shape with schema_version = 2 }) (fun _ -> Ok (int 0)));
  expect "negative metadata rejected" (Stage_error "negative descriptor metadata or stage")
    (fun () -> Callable.of_observation (Typed_closure { base_shape with optional_defaults = -1 }) (fun _ -> Ok (int 0)));
  expect "negative stage rejected" (Stage_error "negative descriptor metadata or stage")
    (fun () -> Callable.of_observation (Typed_closure { base_shape with stages = [-1] }) (fun _ -> Ok (int 0)));
  expect "unknown observation rejected" Unknown_callability (fun () -> guarded_arrow Unknown_observation);
  expect "direct schema rejection" (Unsupported_schema { expected = 1; actual = 0 })
    (fun () -> Callable.of_direct_total_arrow { source_schema = 0; width = 1 } (fun _ -> Ok (int 0)));
  expect "direct zero-width total arrow rejected" (Stage_error "a source total arrow has a positive width")
    (fun () -> Callable.of_direct_total_arrow { source_schema = 1; width = 0 } (fun _ -> Ok (int 0)));
  let direct = Callable.of_direct_total_arrow { source_schema = 1; width = 17 } (fun _ -> Ok (int 10)) in
  check "versioned direct descriptor" ((Callable.describe direct).schema_version = 1);
  check "direct width 17" (scalar_is 10 (Callable.call direct (generated 17)));
  check "direct partial 16 of 17" (Callable.stages (as_callable (returned (Callable.call direct (generated 16)))) = [1]);
  check "direct partial completed" (scalar_is 10 (Callable.call direct (generated 16) |> returned |> as_callable
                                            |> fun f -> Callable.call f [int 17]));
  List.iter (fun arity ->
      let values = generated arity in
      check (Printf.sprintf "handler transfer %d" arity) (validate_transfer arity values = values))
    [0; 1; 2; 16; 17];
  expect "invalid handler vector" (Mismatch "transfer expected 1, supplied 0")
    (fun () -> validate_transfer 1 []);
  Printf.printf "PASS value-call host-model: %d assertions; model arbitrary layouts and stages are not backend guarantees\n" !tests

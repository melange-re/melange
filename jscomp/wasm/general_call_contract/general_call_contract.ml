let schema_version = 1
let errorf format = Printf.ksprintf (fun message -> Error message) format

let positive name value =
  if value > 0 then Ok () else errorf "%s must be positive" name

module Owner = struct
  type t = { compilation_unit : string; typed_unit_evidence : string }

  let of_typed_unit ~compilation_unit ~typed_unit_evidence =
    if String.equal compilation_unit "" then
      Error "typed owner has no compilation unit"
    else if String.equal typed_unit_evidence "" then
      Error "typed owner has no exact unit evidence"
    else Ok { compilation_unit; typed_unit_evidence }

  let equal left right = left = right
end

module Identity = struct
  type t = { owner : Owner.t; stamp : int }

  let of_typed_binder ~owner ~stamp =
    if stamp < 0 then Error "typed binder stamp cannot be negative"
    else Ok { owner; stamp }

  let owner identity = identity.owner
  let equal left right = left = right
end

module Vector = struct
  type 'a t = 'a array

  let empty = [||]
  let of_list = Array.of_list
  let to_list = Array.to_list
  let count = Array.length
  let capacity = Array.length

  let check vector index =
    if index < 0 then errorf "negative vector index %d" index
    else if index >= Array.length vector then
      errorf "vector index %d exceeds actual capacity %d" index
        (Array.length vector)
    else Ok ()

  let get vector index =
    match check vector index with
    | Error _ as error -> error
    | Ok () -> Ok vector.(index)

  let append left right = Array.append left right

  let take vector wanted =
    if wanted < 0 || wanted > Array.length vector then
      errorf "cannot take %d values from capacity %d" wanted
        (Array.length vector)
    else Ok (Array.sub vector 0 wanted)

  let drop vector wanted =
    if wanted < 0 || wanted > Array.length vector then
      errorf "cannot drop %d values from capacity %d" wanted
        (Array.length vector)
    else Ok (Array.sub vector wanted (Array.length vector - wanted))

  let replace vector index value =
    match check vector index with
    | Error _ as error -> error
    | Ok () ->
        let result = Array.copy vector in
        result.(index) <- value;
        Ok result
end

module Source = struct
  type label = Nolabel | Labelled of string | Optional of string
  type mutability = Immutable_capture | Mutable_capture
  type capture = { identity : Identity.t; mutability : mutability }

  type default = {
    runtime_parameter : Identity.t;
    source_binder : Identity.t;
    expression : Identity.t;
    capture_dependencies : Identity.t list;
    parameter_dependencies : Identity.t list;
  }

  type parameter_kind =
    | Ordinary of { source_binder : Identity.t }
    | Optional_parameter of {
        source_binder : Identity.t;
        default : default option;
      }
    | Source_unit

  type parameter = {
    runtime_parameter : Identity.t option;
    label : label;
    kind : parameter_kind;
  }

  type stage = Arguments of int | Unit_activation | Administrative_zero

  type t = {
    owner : Owner.t;
    declaration : Identity.t;
    parameters : parameter list;
    stages : stage list;
    captures : capture list;
  }

  let capture identity mutability = { identity; mutability }

  let default ~runtime_parameter ~source_binder ~expression
      ~capture_dependencies ~parameter_dependencies =
    {
      runtime_parameter;
      source_binder;
      expression;
      capture_dependencies;
      parameter_dependencies;
    }

  let ordinary ~label ~runtime ~source_binder =
    match label with
    | Optional _ ->
        invalid_arg "Source.ordinary: optional label needs Source.optional"
    | Nolabel | Labelled _ ->
        {
          runtime_parameter = Some runtime;
          label;
          kind = Ordinary { source_binder };
        }

  let optional ~label ~runtime ~source_binder ?default () =
    {
      runtime_parameter = Some runtime;
      label = Optional label;
      kind = Optional_parameter { source_binder; default };
    }

  let unit_parameter () =
    { runtime_parameter = None; label = Nolabel; kind = Source_unit }

  let owner authority = authority.owner
  let declaration authority = authority.declaration
  let parameters authority = authority.parameters
  let captures authority = authority.captures
  let stages authority = authority.stages

  let source_arrows = function
    | Arguments width -> width
    | Unit_activation -> 1
    | Administrative_zero -> 0

  let runtime_width = function
    | Arguments width -> width
    | Unit_activation | Administrative_zero -> 0

  let source_arrow_count authority =
    List.fold_left
      (fun total stage -> total + source_arrows stage)
      0 authority.stages

  let stage_count authority = List.length authority.stages

  let stages_after authority index =
    List.filteri (fun position _ -> position > index) authority.stages

  let equal left right = left = right

  let stage authority index =
    if index < 0 then Error "negative source stage index"
    else
      match List.nth_opt authority.stages index with
      | Some stage -> Ok stage
      | None ->
          errorf "stage index %d exceeds actual stage count %d" index
            (stage_count authority)

  let runtime_width_at authority index =
    match stage authority index with
    | Ok stage -> runtime_width stage
    | Error _ -> -1

  let stage_parameters authority index =
    let rec select remaining stages position =
      if position = index then
        match stages with
        | Arguments width :: _ ->
            if List.length remaining < width then
              Error "typed stage parameter underflow"
            else
              Ok (List.filteri (fun position _ -> position < width) remaining)
        | Unit_activation :: _ -> (
            match remaining with
            | parameter :: _ when parameter.kind = Source_unit ->
                Ok [ parameter ]
            | _ -> Error "source unit stage lacks its exact unit parameter")
        | Administrative_zero :: _ -> Ok []
        | [] -> errorf "stage index %d exceeds actual stage count" index
      else
        match stages with
        | [] -> errorf "stage index %d exceeds actual stage count" index
        | Arguments width :: rest ->
            select
              (List.filteri (fun position _ -> position >= width) remaining)
              rest (position + 1)
        | Unit_activation :: rest -> (
            match remaining with
            | _ :: tail -> select tail rest (position + 1)
            | [] -> Error "unit stage parameter underflow")
        | Administrative_zero :: rest -> select remaining rest (position + 1)
    in
    select authority.parameters authority.stages 0

  let stage_payload = function
    | Arguments width -> `Arguments width
    | Unit_activation -> `Unit
    | Administrative_zero -> `Administrative

  let same_owner owner identity = Owner.equal owner (Identity.owner identity)

  let unique identities =
    let seen = Hashtbl.create 16 in
    List.for_all
      (fun identity ->
        if Hashtbl.mem seen identity then false
        else (
          Hashtbl.add seen identity ();
          true))
      identities

  let source_binder (parameter : parameter) =
    match parameter.kind with
    | Ordinary { source_binder } | Optional_parameter { source_binder; _ } ->
        Some source_binder
    | Source_unit -> None

  let make ~owner ~declaration ~parameters ~stages ~captures =
    let fail message = Error ("typed callable declaration: " ^ message) in
    if not (same_owner owner declaration) then
      fail "declaration belongs to another typed unit"
    else if stages = [] then fail "callable has no typed activation stages"
    else if
      List.exists
        (function Arguments width when width <= 0 -> true | _ -> false)
        stages
    then fail "ordinary argument stages must be positive"
    else if
      not
        (List.for_all
           (fun capture -> same_owner owner capture.identity)
           captures)
    then fail "capture belongs to another typed unit"
    else if not (unique (List.map (fun capture -> capture.identity) captures))
    then fail "duplicate lexical capture identity"
    else
      let runtime_identities =
        List.filter_map
          (fun (parameter : parameter) -> parameter.runtime_parameter)
          parameters
      in
      let source_identities = List.filter_map source_binder parameters in
      if not (List.for_all (same_owner owner) runtime_identities) then
        fail "runtime parameter belongs to another typed unit"
      else if not (List.for_all (same_owner owner) source_identities) then
        fail "source parameter belongs to another typed unit"
      else if not (unique runtime_identities) then
        fail "duplicate runtime parameter identity"
      else if
        not
          (unique
             (source_identities
             @ List.map (fun capture -> capture.identity) captures))
      then fail "ambiguous source parameter or capture identity"
      else
        let rec consume total remaining = function
          | [] ->
              if remaining = [] then Ok ()
              else fail "parameters are not covered by exact typed stages"
          | Arguments width :: rest ->
              if width > 1_000_000 || total > 1_000_000 - width then
                fail
                  "declaration exceeds the finite private-model vector budget \
                   (1000000)"
              else if List.length remaining < width then
                fail "argument stage exceeds actual typed parameters"
              else
                let selected =
                  List.filteri (fun position _ -> position < width) remaining
                in
                if
                  List.exists
                    (fun (parameter : parameter) ->
                      parameter.runtime_parameter = None)
                    selected
                then
                  fail
                    "ordinary argument stage contains a source-unit parameter"
                else
                  consume (total + width)
                    (List.filteri
                       (fun position _ -> position >= width)
                       remaining)
                    rest
          | Unit_activation :: rest -> (
              match remaining with
              | parameter :: tail when parameter.kind = Source_unit ->
                  consume total tail rest
              | _ ->
                  fail
                    "unit activation is not paired with its source unit \
                     parameter")
          | Administrative_zero :: rest -> consume total remaining rest
        in
        match consume 0 parameters stages with
        | Error _ as error -> error
        | Ok () ->
            let malformed_labels =
              List.exists
                (fun parameter ->
                  match parameter.label with
                  | Nolabel -> (
                      parameter.kind <> Source_unit
                      &&
                      match parameter.kind with
                      | Optional_parameter _ -> true
                      | _ -> false)
                  | Labelled name -> (
                      String.equal name ""
                      ||
                      match parameter.kind with
                      | Ordinary _ -> false
                      | Optional_parameter _ | Source_unit -> true)
                  | Optional name -> (
                      String.equal name ""
                      ||
                      match parameter.kind with
                      | Optional_parameter _ -> false
                      | Ordinary _ | Source_unit -> true))
                parameters
            in
            if malformed_labels then
              fail "parameter label and typed parameter kind disagree"
            else
              let capture_ids =
                List.map (fun capture -> capture.identity) captures
              in
              let validate_default sequence_index (parameter : parameter) =
                match parameter.kind with
                | Optional_parameter
                    {
                      source_binder = default_source_binder;
                      default = Some default;
                    } ->
                    let runtime_parameter =
                      match parameter.runtime_parameter with
                      | Some identity -> identity
                      | None -> assert false
                    in
                    if
                      not
                        (Identity.equal runtime_parameter
                           default.runtime_parameter)
                    then
                      fail
                        (Printf.sprintf
                           "optional default runtime parameter differs from \
                            its typed runtime option slot: actual=%d \
                            expected=%d"
                           runtime_parameter.Identity.stamp
                           default.runtime_parameter.Identity.stamp)
                      (* The slightly verbose check below is intentionally exact identity,
                       not a comparison of source or pretty-printed names. *)
                    else if
                      not
                        (Identity.equal default_source_binder
                           default.source_binder)
                    then
                      fail
                        "optional default source binder differs from its typed \
                         source binder"
                    else if not (same_owner owner default.expression) then
                      fail "default expression belongs to another typed unit"
                    else if
                      not
                        (List.for_all (same_owner owner)
                           default.capture_dependencies)
                    then
                      fail
                        "default capture dependency belongs to another typed \
                         unit"
                    else if
                      not
                        (List.for_all (same_owner owner)
                           default.parameter_dependencies)
                    then
                      fail
                        "default parameter dependency belongs to another typed \
                         unit"
                    else if
                      (not (unique default.capture_dependencies))
                      || not (unique default.parameter_dependencies)
                    then
                      fail
                        "default dependencies must be an exact duplicate-free \
                         typed identity set"
                    else if
                      not
                        (List.for_all
                           (fun dependency ->
                             List.exists (Identity.equal dependency) capture_ids)
                           default.capture_dependencies)
                    then
                      fail
                        "default capture dependency is absent from typed \
                         lexical captures"
                    else
                      let earlier =
                        List.filteri
                          (fun position _ -> position < sequence_index)
                          parameters
                        |> List.filter_map source_binder
                      in
                      if
                        not
                          (List.for_all
                             (fun dependency ->
                               List.exists (Identity.equal dependency) earlier)
                             default.parameter_dependencies)
                      then
                        fail
                          "default parameter dependency is not an exact \
                           earlier Typedtree binder"
                      else Ok ()
                | Optional_parameter { default = None; _ }
                | Ordinary _ | Source_unit ->
                    Ok ()
              in
              let rec defaults position = function
                | [] -> Ok { owner; declaration; parameters; stages; captures }
                | parameter :: rest -> (
                    match validate_default position parameter with
                    | Error _ as error -> error
                    | Ok () -> defaults (position + 1) rest)
              in
              defaults 0 parameters
end

module Registration = struct
  type t = { function_source : Source.t; code_identity : string }

  let make function_source ~code_identity =
    if String.equal code_identity "" then
      Error "generated code identity cannot be empty"
    else Ok { function_source; code_identity }
end

module Runtime = struct
  type activation_key = unit ref

  (* A callback can propose several continuations, including none. Only the
     exact ticket selected by a checked return authorizes an explicit residual.
     No child list or traversal is needed to revoke all the other proposals. *)
  type handoff =
    | Running
    | Closed
    | In_admin
    | Finished
    | Published of unit ref

  type value =
    | Int of int
    | Bool of bool
    | Unit
    | Optional_none
    | Optional_some of value
    | Sub_path of int * value
    | Cell_value of cell
    | Callable_value of callable
    | Foreign_opaque of string

  and cell = { cell_identity : Identity.t; mutable contents : value }

  and callable = {
    authority : Source.t;
    stage_index : int;
    pending : slot Vector.t;
    supplied : int;
    captures : capture Vector.t;
    history : value Vector.t Vector.t;
    argument_history : slot Vector.t Vector.t;
    engine : engine;
    invocation_token : unit ref;
    frame : unit ref;
    completed : bool;
    handoff : handoff Atomic.t;
    execution_ancestry : execution_link option;
  }

  and execution_link = {
    completed_stage_callable : callable;
    ticket : unit ref;
  }

  and capture =
    | Immutable of { identity : Identity.t; contents : value }
    | Mutable of cell

  and default_value = {
    activated_default : Source.default;
    activated_value : value;
    (* One evaluation is provenance, even if two evaluations return equal integers.
       This token is not a callable address or a foreign callability test. *)
    activated_stamp : unit ref;
    default_stage : int;
    default_arguments : slot Vector.t Vector.t;
    activated_captures : capture Vector.t;
  }

  and operand_origin =
    | Positional
    | Labelled_argument
    | Optional_present
    | Optional_omitted_without_default
    | Default_activated of default_value

  and operand = {
    parameter : Source.parameter;
    value : value;
    origin : operand_origin;
    operand_frame : unit ref;
  }

  and slot = Pending | Bound of operand

  and 'a root = {
    root_frame : activation_key;
    root_owner : Owner.t;
    root_declaration : Identity.t;
    root_stage : int;
    root_kind : [ `Arguments | `Captures ];
    root_count : int;
    root_capacity : int;
    root_values : 'a Vector.t;
  }

  and execution = {
    execution_self : callable;
    execution_stage : Source.stage;
    execution_arguments : value Vector.t;
    execution_captures : capture Vector.t;
    execution_stage_index : int;
  }

  and default_execution = {
    default_self : callable;
    default_description : Source.default;
    default_pending : slot Vector.t;
    default_captures : capture Vector.t;
    default_stage_index : int;
  }

  and engine = {
    execute : execution -> (value, string) result;
    activate_default : default_execution -> (value, string) result;
  }

  type activation =
    | Zero_activation
    | Complete_activation
    | Partial_activation of { supplied : int; capacity : int }

  let int value = Int value
  let bool value = Bool value
  let unit = Unit
  let optional_none = Optional_none
  let optional_some value = Optional_some value
  let foreign_opaque name = Foreign_opaque name

  let sub_path field value =
    if field < 0 then invalid_arg "immutable tuple field cannot be negative";
    Sub_path (field, value)

  (* Only the execution view is unwrapped. In particular, keep [Some] and
     nested options, but do not expose a projection route as their payload. *)
  let rec erase_projection = function
    | Sub_path (_, value) -> erase_projection value
    | Optional_some value -> Optional_some (erase_projection value)
    | value -> value

  let callable_value callable = Callable_value callable
  let cell identity contents = { cell_identity = identity; contents }
  let cell_value cell = Cell_value cell
  let cell_identity cell = cell.cell_identity
  let read_cell (cell : cell) = erase_projection cell.contents
  let write_cell (cell : cell) value = cell.contents <- value
  let immutable_capture identity contents = Immutable { identity; contents }
  let mutable_capture cell = Mutable cell

  let capture_identity = function
    | Immutable { identity; _ } -> identity
    | Mutable cell -> cell.cell_identity

  let capture_value = function
    | Immutable { contents; _ } -> erase_projection contents
    | Mutable cell -> Cell_value cell

  let as_int = function
    | Int value -> Ok value
    | _ -> Error "runtime value is not an integer"

  let as_bool = function
    | Bool value -> Ok value
    | _ -> Error "runtime value is not a boolean"

  let check_handoff callable =
    match callable.execution_ancestry with
    | None -> Ok ()
    | Some { completed_stage_callable; ticket } -> (
        (* Completed selves may inspect their own roots even for an internal
           administrative transition. They cannot be opened for execution. *)
        match Atomic.get completed_stage_callable.handoff with
        | Published selected when selected == ticket -> Ok ()
        | _ when callable.completed -> Ok ()
        | _ -> Error "continuation was not published by its parent")

  let check_open callable =
    if callable.completed then
      Error
        "completed source stage cannot be replayed; use checked source reentry \
         for recursion"
    else check_handoff callable

  let as_callable = function
    | Callable_value callable ->
        Result.map (fun () -> callable) (check_open callable)
    | _ -> Error "runtime value has no checked local callable authority"

  let authority callable = callable.authority
  let stage_index callable = callable.stage_index
  let supplied_count callable = callable.supplied
  let pending callable = callable.pending
  let captures callable = callable.captures
  let argument_history callable = callable.argument_history
  let activation_key callable = callable.frame

  let operand callable parameter origin value =
    { parameter; value; origin; operand_frame = callable.frame }

  let operand_origin operand = operand.origin
  let operand_value operand = operand.value
  let operand_parameter operand = operand.parameter
  let execution_arguments execution = execution.execution_arguments
  let execution_captures execution = execution.execution_captures
  let execution_stage execution = execution.execution_stage
  let execution_self execution = execution.execution_self
  let execution_stage_index execution = execution.execution_stage_index
  let execution_history execution = execution.execution_self.history

  let empty_pending authority index =
    match Source.stage authority index with
    | Error message -> Error message
    | Ok (Source.Arguments width) ->
        Ok (Vector.of_list (List.init width (fun _ -> Pending)))
    | Ok (Source.Unit_activation | Source.Administrative_zero) ->
        Ok Vector.empty

  let reenter_source execution =
    let callable = execution.execution_self in
    if Atomic.get callable.handoff = Closed then
      Error "cannot reenter a failed execution"
    else if callable.stage_index <> 0 then
      Error
        "source reentry requires the original first-stage engine, not a later \
         continuation"
    else
      match empty_pending callable.authority 0 with
      | Error _ as error -> error
      | Ok pending ->
          Ok
            {
              authority = callable.authority;
              stage_index = 0;
              pending;
              supplied = 0;
              captures = callable.captures;
              history = Vector.empty;
              argument_history = Vector.empty;
              engine = callable.engine;
              invocation_token = ref ();
              frame = ref ();
              completed = false;
              handoff = Atomic.make Closed;
              execution_ancestry = None;
            }

  let enter_stage execution ~next_stage ~engine =
    let callable = execution.execution_self in
    let index = callable.stage_index + 1 in
    if Atomic.get callable.handoff <> Running then
      Error "continuation proposal requires a running parent callback"
    else if execution.execution_stage_index <> callable.stage_index then
      Error "stage execution does not belong to its callable"
    else if not (Source.equal next_stage callable.authority) then
      Error "continuation authority differs from its typed declaration"
    else if Source.stages_after callable.authority callable.stage_index = []
    then Error "cannot create a continuation after the final typed stage"
    else if
      match execution.execution_stage with
      | Source.Arguments width ->
          width <> Vector.capacity execution.execution_arguments
      | Source.Administrative_zero ->
          Vector.capacity execution.execution_arguments <> 0
      | Source.Unit_activation ->
          Vector.to_list execution.execution_arguments <> [ Unit ]
    then Error "execution arguments do not match exact current stage width"
    else
      match
        ( Source.stage_parameters next_stage index,
          empty_pending next_stage index )
      with
      | Ok parameters, Ok pending
        when List.length parameters
             =
             match Source.stage next_stage index with
             | Ok (Source.Arguments width) -> width
             | Ok Source.Unit_activation -> 1
             | Ok Source.Administrative_zero -> 0
             | Error _ -> -1 ->
          let history =
            Vector.append callable.history
              (Vector.of_list [ execution.execution_arguments ])
          in
          let argument_history =
            Vector.append callable.argument_history
              (Vector.of_list [ callable.pending ])
          in
          Ok
            {
              callable with
              stage_index = index;
              pending;
              supplied = 0;
              history;
              argument_history;
              engine;
              frame = ref ();
              completed = false;
              execution_ancestry =
                Some { completed_stage_callable = callable; ticket = ref () };
            }
      | Error message, _ -> Error message
      | _, Error message -> Error message
      | _ -> Error "next-stage logical and runtime widths differ"

  let current_stage callable =
    match Source.stage callable.authority callable.stage_index with
    | Ok stage -> stage
    | Error message -> invalid_arg message

  let get result =
    match result with Ok value -> value | Error message -> invalid_arg message

  let check_extent authority ~stage ~kind ~count values =
    let capacity = Vector.capacity values in
    if stage < 0 || stage >= Source.stage_count authority then
      errorf "root stage %d is outside its declaration" stage
    else if count < 0 || count > capacity then
      errorf "root count %d is outside actual capacity %d" count capacity
    else if Vector.count values <> capacity then
      Error "root count/capacity disagree with actual vector storage"
    else if
      match kind with
      | `Arguments -> Source.runtime_width_at authority stage <> capacity
      | `Captures ->
          List.length (Source.captures authority) <> capacity
          || count <> capacity
    then Error "root shape does not match its checked declaration"
    else Ok ()

  let root callable kind count values =
    get
      (check_extent callable.authority ~stage:callable.stage_index ~kind ~count
         values);
    {
      root_frame = callable.frame;
      root_owner = Source.owner callable.authority;
      root_declaration = Source.declaration callable.authority;
      root_stage = callable.stage_index;
      root_kind = kind;
      root_count = count;
      root_capacity = Vector.capacity values;
      root_values = values;
    }

  let argument_root callable =
    root callable `Arguments callable.supplied callable.pending

  let capture_root callable =
    root callable `Captures (Vector.count callable.captures) callable.captures

  let check_root callable candidate expected =
    let ( let* ) = Result.bind in
    let* () = check_handoff callable in
    if
      candidate.root_frame != callable.frame
      || candidate.root_values != expected.root_values
      || candidate.root_kind <> expected.root_kind
      || candidate.root_stage <> callable.stage_index
      || candidate.root_count <> expected.root_count
      || candidate.root_capacity <> expected.root_capacity
      || (not
            (Owner.equal candidate.root_owner (Source.owner callable.authority)))
      || not
           (Identity.equal candidate.root_declaration
              (Source.declaration callable.authority))
    then Error "root does not belong to this exact stage of the callable"
    else Ok ()

  let check_argument_root callable candidate =
    check_root callable candidate (argument_root callable)

  let check_capture_root callable candidate =
    check_root callable candidate (capture_root callable)

  let find_capture callable identity =
    let ( let* ) = Result.bind in
    let* () = check_handoff callable in
    match
      List.find_opt
        (fun capture -> Identity.equal identity (capture_identity capture))
        (Vector.to_list callable.captures)
    with
    | Some capture -> Ok capture
    | None ->
        errorf "capture identity is absent from the checked lexical layout"

  let read_capture callable identity =
    match find_capture callable identity with
    | Error _ as error -> error
    | Ok capture -> (
        match
          List.find_opt
            (fun (specification : Source.capture) ->
              Identity.equal identity specification.identity)
            (Source.captures callable.authority)
        with
        | Some specification -> (
            match (specification.Source.mutability, capture) with
            | Immutable_capture, Immutable { contents; _ } ->
                Ok (erase_projection contents)
            | Mutable_capture, Mutable cell -> Ok (read_cell cell)
            | Immutable_capture, Mutable _ ->
                Error "immutable capture was paired with mutable storage"
            | Mutable_capture, Immutable _ ->
                Error "mutable capture was paired with immutable storage")
        | None -> Error "capture identity has no typed declaration")

  let write_capture callable identity replacement =
    match find_capture callable identity with
    | Error _ as error -> error
    | Ok capture -> (
        let specification =
          List.find_opt
            (fun (specification : Source.capture) ->
              Identity.equal identity specification.identity)
            (Source.captures callable.authority)
        in
        match (specification, capture) with
        | Some { Source.mutability = Source.Mutable_capture; _ }, Mutable cell
          ->
            write_cell cell replacement;
            Ok ()
        | Some { Source.mutability = Source.Immutable_capture; _ }, _ ->
            Error "attempt to mutate an immutable lexical capture"
        | Some { Source.mutability = Source.Mutable_capture; _ }, Immutable _ ->
            Error
              "mutable capture declaration was paired with immutable storage"
        | None, _ -> Error "capture identity has no typed declaration")

  let validate_captures authority captures =
    let expected = Source.captures authority in
    let actual = Vector.to_list captures in
    if List.compare_lengths expected actual <> 0 then
      errorf "capture count %d differs from typed count %d" (List.length actual)
        (List.length expected)
    else
      let rec check pairs =
        match pairs with
        | [] -> Ok ()
        | (specification, actual) :: rest -> (
            if
              not
                (Identity.equal specification.Source.identity
                   (capture_identity actual))
            then
              Error "capture identity/order differs from typed lexical layout"
            else
              match (specification.Source.mutability, actual) with
              | Source.Immutable_capture, Immutable _
              | Source.Mutable_capture, Mutable _ ->
                  check rest
              | Source.Immutable_capture, Mutable _ ->
                  Error "immutable declaration received mutable capture storage"
              | Source.Mutable_capture, Immutable _ ->
                  Error "mutable declaration received immutable capture storage"
            )
      in
      check (List.combine expected actual)

  let make authority ~captures:capture_list ~engine =
    match empty_pending authority 0 with
    | Error _ as error -> error
    | Ok pending -> (
        let captures = Vector.of_list capture_list in
        match validate_captures authority captures with
        | Error _ as error -> error
        | Ok () ->
            Ok
              {
                authority;
                stage_index = 0;
                pending;
                supplied = 0;
                captures;
                history = Vector.empty;
                argument_history = Vector.empty;
                engine;
                invocation_token = ref ();
                frame = ref ();
                completed = false;
                handoff = Atomic.make Closed;
                execution_ancestry = None;
              })

  let parameter_runtime (parameter : Source.parameter) =
    parameter.Source.runtime_parameter

  let origin_valid parameter origin default_origin =
    match (parameter.Source.label, parameter.Source.kind, origin) with
    | Source.Nolabel, Source.Ordinary _, Positional -> true
    | Source.Labelled _, Source.Ordinary _, Labelled_argument -> true
    | Source.Optional _, Source.Optional_parameter _, Optional_present -> true
    | ( Source.Optional _,
        Source.Optional_parameter { default = None; _ },
        Optional_omitted_without_default ) ->
        true
    | ( Source.Optional _,
        Source.Optional_parameter { default = Some expected; _ },
        Default_activated _ ) -> (
        match default_origin with
        | Some actual -> actual == expected || actual = expected
        | None -> false)
    | _ -> false

  let merge callable operands =
    let parameters =
      match Source.stage_parameters callable.authority callable.stage_index with
      | Ok parameters -> parameters
      | Error message -> invalid_arg message
    in
    let add pending operand =
      if operand.operand_frame != callable.frame then
        Error "operand belongs to a different activation frame"
      else
        let index =
          List.find_mapi
            (fun index parameter ->
              match
                ( parameter_runtime parameter,
                  parameter_runtime operand.parameter )
              with
              | Some expected, Some actual when Identity.equal expected actual
                ->
                  Some index
              | _ -> None)
            parameters
        in
        match index with
        | None ->
            Error
              "operand has no exact runtime parameter in the current typed \
               stage"
        | Some index -> (
            let expected = List.nth parameters index in
            if expected <> operand.parameter then
              Error
                "operand source metadata differs from its exact runtime \
                 parameter"
            else
              let default_origin =
                match operand.origin with
                | Default_activated value -> Some value.activated_default
                | _ -> None
              in
              if not (origin_valid expected operand.origin default_origin) then
                Error
                  "operand origin is incompatible with typed label/default \
                   metadata"
              else
                match Vector.get pending index with
                | Error _ as error -> error
                | Ok (Bound _) ->
                    Error "duplicate argument bound to one typed runtime slot"
                | Ok Pending -> Vector.replace pending index (Bound operand))
    in
    let rec loop pending = function
      | [] -> Ok pending
      | operand :: rest -> (
          match add pending operand with
          | Error _ as error -> error
          | Ok pending -> loop pending rest)
    in
    match current_stage callable with
    | Source.Arguments _ -> loop callable.pending operands
    | Source.Administrative_zero ->
        if operands = [] then Ok Vector.empty
        else Error "zero-width activation received runtime operands"
    | Source.Unit_activation ->
        if operands = [] then Ok Vector.empty
        else Error "unit activation uses Runtime.apply_positional"

  let count_bound pending =
    List.fold_left
      (fun count -> function Bound _ -> count + 1 | Pending -> count)
      0 (Vector.to_list pending)

  let preview callable operands =
    match
      Result.bind (check_open callable) (fun () -> merge callable operands)
    with
    | Error _ as error -> error
    | Ok pending ->
        let supplied = count_bound pending in
        let capacity = Vector.capacity pending in
        if supplied = capacity then
          Ok
            ( pending,
              match current_stage callable with
              | Source.Unit_activation | Source.Administrative_zero ->
                  Zero_activation
              | Source.Arguments _ -> Complete_activation )
        else Ok (pending, Partial_activation { supplied; capacity })

  let next_stage callable pending =
    { callable with pending; supplied = count_bound pending }

  let rec apply callable operands =
    match current_stage callable with
    | Source.Unit_activation ->
        Error
          "source unit activation requires Runtime.apply_positional with an \
           explicit unit operand"
    | Source.Administrative_zero | Source.Arguments _ -> (
        match preview callable operands with
        | Error _ as error -> error
        | Ok (pending, Partial_activation _) ->
            Ok (Callable_value (next_stage callable pending))
        | Ok (pending, (Complete_activation | Zero_activation)) ->
            activate (next_stage callable pending))

  and activate callable =
    (* Even unit/administrative calls need a fresh completed parent per execution. *)
    execute_frame { callable with frame = ref () }

  and execute_frame callable =
    let callable =
      { callable with completed = true; handoff = Atomic.make Running }
    in
    let stage = current_stage callable in
    let values =
      match stage with
      | Source.Arguments width ->
          let slots = Vector.to_list callable.pending in
          if
            List.length slots <> width
            || List.exists (fun slot -> slot = Pending) slots
          then Error "complete activation still has a pending typed slot"
          else
            Ok
              (Vector.of_list
                 (List.map
                    (function
                      | Bound operand -> erase_projection operand.value
                      | Pending -> assert false)
                    slots))
      | Source.Unit_activation -> Ok (Vector.of_list [ Unit ])
      | Source.Administrative_zero -> Ok Vector.empty
    in
    match values with
    | Error _ as error -> error
    | Ok arguments -> (
        let execution =
          {
            execution_self = callable;
            execution_stage = stage;
            execution_arguments = arguments;
            execution_captures = callable.captures;
            execution_stage_index = callable.stage_index;
          }
        in
        (* Close the proposal window on every exit, including exceptions.
           Validation below may publish one ticket, never a whole family. *)
        let result =
          Fun.protect
            ~finally:(fun () -> Atomic.set callable.handoff Closed)
            (fun () -> callable.engine.execute execution)
        in
        match result with
        | Error _ as error -> error
        | Ok value -> continue callable value)

  and continue previous result =
    let remaining =
      Source.stages_after previous.authority previous.stage_index
    in
    let finish value =
      Atomic.set previous.handoff Finished;
      Ok value
    in
    match (remaining, result) with
    (* A final callback can return an independently callable value. This is not
       a declared transition, even when that value starts at width zero. *)
    | [], (Callable_value entry as value) ->
        Result.bind (check_open entry) (fun () -> finish value)
    | [], value -> finish value
    | _ :: _, Callable_value next -> (
        if next.invocation_token != previous.invocation_token then
          Error
            "returned continuation does not belong to this exact source \
             invocation"
        else
          let actual =
            Source.stages next.authority
            |> List.filteri (fun index _ -> index >= next.stage_index)
          in
          if not (Source.equal previous.authority next.authority) then
            Error "returned callable has different typed declaration authority"
          else if next.stage_index <> previous.stage_index + 1 then
            Error
              "returned callable does not advance exactly one typed source \
               stage"
          else if next.completed then
            Error "returned continuation already executed"
          else if next.supplied <> 0 || count_bound next.pending <> 0 then
            Error
              "returned continuation already contains unobserved source \
               arguments"
          else if Vector.count next.history <> Vector.count previous.history + 1
          then Error "returned continuation has the wrong source history extent"
          else if actual <> remaining then
            Error
              "returned callable stage layout differs from the checked \
               continuation"
          else
            match next.execution_ancestry with
            | None -> Error "returned continuation has no parent"
            | Some { completed_stage_callable; ticket } -> (
                if completed_stage_callable != previous then
                  Error
                    "returned continuation does not descend from the exact \
                     completed stage execution"
                else
                  match current_stage next with
                  | Source.Administrative_zero ->
                      (* Fresh source recursion through the retained parent is
                         valid while this checked child runs. Only [Running]
                         can propose children, and no ticket is published here.
                         On success [finish] commits the handoff; otherwise
                         close it on both Error and exception. *)
                      Fun.protect
                        ~finally:(fun () ->
                          ignore
                            (Atomic.compare_and_set previous.handoff In_admin
                               Closed))
                        (fun () ->
                          Atomic.set previous.handoff In_admin;
                          Result.bind (activate next) finish)
                  | Source.Unit_activation | Source.Arguments _ ->
                      Atomic.set previous.handoff (Published ticket);
                      Ok (Callable_value next)))
    | _ :: _, _ ->
        Error "a declared continuation stage returned a non-callable result"

  and apply_result result values =
    match (result, values) with
    | value, [] -> Ok value
    | Callable_value callable, values -> apply_positional callable values
    | _, _ :: _ ->
        Error "overapplication to a value without checked call authority"

  and apply_positional callable values =
    let ( let* ) = Result.bind in
    let* () = check_open callable in
    match current_stage callable with
    | Source.Administrative_zero -> (
        match activate callable with
        | Error _ as error -> error
        | Ok result -> apply_result result values)
    | Source.Unit_activation -> (
        match values with
        | Unit :: extra -> (
            match activate callable with
            | Error _ as error -> error
            | Ok result -> apply_result result extra)
        | [] ->
            Error "source unit activation requires the explicit unit argument"
        | _ -> Error "source unit activation requires unit")
    | Source.Arguments width -> (
        let rec split acc wanted rest =
          match (wanted, rest) with
          | 0, _ | _, [] -> (List.rev acc, rest)
          | _, value :: tail -> split (value :: acc) (wanted - 1) tail
        in
        let consumed, extra = split [] (width - callable.supplied) values in
        match positional_operands callable consumed with
        | Error _ as error -> error
        | Ok operands -> (
            match apply callable operands with
            | Error _ as error -> error
            | Ok result -> apply_result result extra))

  and positional_operands callable values =
    let ( let* ) = Result.bind in
    let* () = check_open callable in
    let parameters =
      get (Source.stage_parameters callable.authority callable.stage_index)
    in
    if
      not
        (List.for_all
           (fun parameter ->
             match (parameter.Source.label, parameter.Source.kind) with
             | Source.Nolabel, Source.Ordinary _ -> true
             | _ -> false)
           parameters)
    then Error "labelled/optional arguments require typed Staging"
    else
      let rec select values parameters pending =
        match (values, parameters, pending) with
        | [], _, _ -> Ok []
        | values, _ :: remaining, Bound _ :: slots ->
            select values remaining slots
        | value :: rest, parameter :: remaining, Pending :: slots -> (
            match select rest remaining slots with
            | Error _ as error -> error
            | Ok tail -> Ok (operand callable parameter Positional value :: tail)
            )
        | _ -> Error "wrong positional width for exact typed stage"
      in
      select values parameters (Vector.to_list callable.pending)

  let evaluate_default callable ~pending description =
    let parameters =
      get (Source.stage_parameters callable.authority callable.stage_index)
    in
    if Vector.capacity pending <> List.length parameters then
      Error "default evaluation received the wrong stage width"
    else
      let belongs =
        List.exists
          (fun parameter ->
            match parameter.Source.kind with
            | Source.Optional_parameter { default = Some default; _ } ->
                default = description
            | _ -> false)
          parameters
      in
      if not belongs then
        Error
          "default expression does not belong to the exact current optional \
           parameter"
      else
        let execution =
          {
            default_self = callable;
            default_description = description;
            default_pending = pending;
            default_captures = callable.captures;
            default_stage_index = callable.stage_index;
          }
        in
        match callable.engine.activate_default execution with
        | Error _ as error -> error
        | Ok value ->
            let default_arguments =
              Vector.append callable.argument_history
                (Vector.of_list [ pending ])
            in
            Ok
              {
                activated_default = description;
                activated_value = value;
                activated_stamp = ref ();
                default_stage = callable.stage_index;
                default_arguments;
                activated_captures = callable.captures;
              }

  let default_value value = value.activated_value
  let default_description value = value.activated_default

  let same_default_evaluation left right =
    left.activated_stamp == right.activated_stamp

  let default_binding execution identity =
    let description = execution.default_description in
    if
      List.exists (Identity.equal identity)
        description.Source.capture_dependencies
    then
      match find_capture execution.default_self identity with
      | Error _ as error -> error
      | Ok capture -> Ok (capture_value capture)
    else if
      List.exists (Identity.equal identity)
        description.Source.parameter_dependencies
    then
      let authority = authority execution.default_self in
      let parameters =
        get (Source.stage_parameters authority execution.default_stage_index)
      in
      let stage_values =
        List.rev (Vector.to_list execution.default_self.history)
      in
      let matching_binder (parameter : Source.parameter) =
        match parameter.Source.kind with
        | Source.Ordinary { source_binder }
        | Source.Optional_parameter { source_binder; _ } ->
            Identity.equal source_binder identity
        | Source_unit -> false
      in
      let rec find_earlier stage_index history =
        if stage_index < 0 then
          Error
            "default parameter dependency was not bound in any earlier source \
             stage"
        else
          match (get (Source.stage authority stage_index), history) with
          | Source.Arguments _, frame :: earlier -> (
              let parameters =
                get (Source.stage_parameters authority stage_index)
              in
              let rec find_parameter parameters values =
                match (parameters, values) with
                | parameter :: _, value :: _ when matching_binder parameter ->
                    Ok (erase_projection value)
                | _ :: parameters, _ :: values ->
                    find_parameter parameters values
                | _ ->
                    Error
                      "default dependency is absent from its exact earlier \
                       source stage"
              in
              match find_parameter parameters (Vector.to_list frame) with
              | Ok value -> Ok value
              | Error _ -> find_earlier (stage_index - 1) earlier)
          | (Source.Unit_activation | Source.Administrative_zero), _ :: earlier
            ->
              find_earlier (stage_index - 1) earlier
          | _, [] ->
              Error
                "default source history is shorter than its declared stage \
                 index"
      in
      let rec find_current parameters slots =
        match (parameters, slots) with
        | parameter :: remaining, Bound operand :: slots ->
            if matching_binder parameter then
              Ok (erase_projection operand.value)
            else find_current remaining slots
        | parameter :: _, Pending :: _ when matching_binder parameter ->
            Error
              "default parameter dependency was not activated in declaration \
               order"
        | _ :: remaining, _ :: slots -> find_current remaining slots
        | _ -> find_earlier (execution.default_stage_index - 1) stage_values
      in
      find_current parameters (Vector.to_list execution.default_pending)
    else Error "identity is not a typed dependency of this default expression"
end

module Staging = struct
  type argument =
    | Positional of Runtime.value
    | Labelled of string * Runtime.value
    | Optional of string * Runtime.value option

  (* Absence is resolved at saturation, never in a partial. Reserve a single
     completed frame for these cells: inspection is pure, execution one-shot. *)
  type seal = { completed : Runtime.callable; used : bool Atomic.t }

  type t = {
    callable : Runtime.callable;
    seal : seal option;
    operands : Runtime.operand list;
    pending : Runtime.slot Vector.t;
    activation : Runtime.activation;
  }

  let callable prepared = prepared.callable
  let operands prepared = prepared.operands
  let pending prepared = prepared.pending
  let activation prepared = prepared.activation

  let ( let* ) result next =
    match result with Ok value -> next value | Error _ as error -> error

  let prepare callable arguments =
    let* () = Runtime.check_open callable in
    match Runtime.current_stage callable with
    | Source.Unit_activation | Source.Administrative_zero ->
        Error
          "label/default resolution applies to ordinary argument stages; use \
           explicit zero activation"
    | Source.Arguments _ ->
        let* parameters =
          Source.stage_parameters
            (Runtime.authority callable)
            (Runtime.stage_index callable)
        in
        let original = Runtime.pending callable in
        let fresh_arguments = ref [] in
        let identity_of (parameter : Source.parameter) =
          parameter.runtime_parameter
        in
        let same_parameter left right =
          match (identity_of left, identity_of right) with
          | Some left, Some right -> Identity.equal left right
          | None, _ | _, None -> false
        in
        let bind pending operand =
          match
            List.find_mapi
              (fun index parameter ->
                if same_parameter parameter operand.Runtime.parameter then
                  Some index
                else None)
              parameters
          with
          | None -> Error "typed argument has no slot in this source stage"
          | Some index -> (
              let* slot = Vector.get pending index in
              match slot with
              | Runtime.Bound _ ->
                  Error "duplicate argument for one exact source parameter"
              | Pending ->
                  fresh_arguments := operand :: !fresh_arguments;
                  Vector.replace pending index (Bound operand))
        in
        let find_label label optional =
          let matches (parameter : Source.parameter) =
            match (parameter.label, parameter.kind, optional) with
            | Source.Labelled expected, Source.Ordinary _, false ->
                String.equal expected label
            | Source.Optional expected, Source.Optional_parameter _, true ->
                String.equal expected label
            | _ -> false
          in
          match List.filter matches parameters with
          | [ parameter ] ->
              let rec original_pending remaining slots =
                match (remaining, slots) with
                | candidate :: _, Runtime.Bound _ :: _
                  when same_parameter candidate parameter ->
                    Error
                      "source argument is already bound by an earlier partial \
                       call"
                | candidate :: _, Runtime.Pending :: _
                  when same_parameter candidate parameter ->
                    Ok parameter
                | _ :: rest, _ :: slots -> original_pending rest slots
                | _ -> Error "internal typed label identity mismatch"
              in
              original_pending parameters (Vector.to_list original)
          | [] ->
              errorf
                "label %s is not a pending parameter of the checked declaration"
                label
          | _ -> errorf "label %s is ambiguous in the checked declaration" label
        in
        let rec resolve pending = function
          | [] -> Ok pending
          | argument :: rest ->
              let* current_operand =
                match argument with
                | Positional value ->
                    let rec positional parameters slots =
                      match (parameters, slots) with
                      | ( (parameter : Source.parameter) :: rest,
                          Runtime.Pending :: _ )
                        when parameter.label = Source.Nolabel
                             &&
                             match parameter.kind with
                             | Source.Ordinary _ -> true
                             | _ -> false ->
                          Ok
                            (Runtime.operand callable parameter
                               Runtime.Positional value)
                      | _ :: rest, _ :: slots -> positional rest slots
                      | _ ->
                          Error
                            "positional argument has no pending Nolabel source \
                             parameter"
                    in
                    positional parameters (Vector.to_list pending)
                | Labelled (label, value) ->
                    let* parameter = find_label label false in
                    Ok
                      (Runtime.operand callable parameter
                         Runtime.Labelled_argument value)
                | Optional (label, Some value) ->
                    let* parameter = find_label label true in
                    let payload =
                      match parameter.Source.kind with
                      | Source.Optional_parameter { default = None; _ } ->
                          Runtime.optional_some value
                      | _ -> value
                    in
                    Ok
                      (Runtime.operand callable parameter
                         Runtime.Optional_present payload)
                | Optional (_, None) ->
                    Error "internal omission must use typed default activation"
              in
              let* pending = bind pending current_operand in
              resolve pending rest
        in
        let omitted =
          List.filter_map
            (function Optional (label, None) -> Some label | _ -> None)
            arguments
        in
        let present =
          List.filter
            (function Optional (_, None) -> false | _ -> true)
            arguments
        in
        let* pending = resolve original present in
        (* A source adapter supplies omission evidence even for compiler-inserted
           erasure. A missing label is not evidence: it can be a partial call. *)
        let rec validate_omissions seen = function
          | [] -> Ok ()
          | label :: rest ->
              let* parameter = find_label label true in
              if List.mem label seen then Error "duplicate optional omission"
              else if
                List.exists
                  (fun existing ->
                    same_parameter existing.Runtime.parameter parameter)
                  !fresh_arguments
              then Error "optional argument is both present and omitted"
              else validate_omissions (label :: seen) rest
        in
        let* () = validate_omissions [] omitted in
        let ready =
          List.for_all2
            (fun (parameter : Source.parameter) slot ->
              match (slot, parameter.label) with
              | Runtime.Bound _, _ -> true
              | Runtime.Pending, Source.Optional label -> List.mem label omitted
              | Runtime.Pending, _ -> false)
            parameters (Vector.to_list pending)
        in
        if omitted <> [] && not ready then
          Error
            "cannot activate an omission before all other arguments are \
             resolved"
        else
          let slots = Array.of_list (Vector.to_list pending) in
          let fresh = ref !fresh_arguments in
          let rec activate index remaining =
            if index = Array.length slots then Ok ()
            else
              match remaining with
              | [] -> Error "default activation exceeded typed parameter vector"
              | (parameter : Source.parameter) :: rest -> (
                  let next () = activate (index + 1) rest in
                  match (parameter.kind, slots.(index)) with
                  | Source.Optional_parameter { default; _ }, Runtime.Pending
                    when ready -> (
                      match default with
                      | None ->
                          let operand =
                            Runtime.operand callable parameter
                              Runtime.Optional_omitted_without_default
                              Runtime.optional_none
                          in
                          slots.(index) <- Bound operand;
                          fresh := operand :: !fresh;
                          next ()
                      | Some default ->
                          let pending = Vector.of_list (Array.to_list slots) in
                          let* value =
                            Runtime.evaluate_default callable ~pending default
                          in
                          let operand =
                            Runtime.operand callable parameter
                              (Runtime.Default_activated value)
                              (Runtime.default_value value)
                          in
                          fresh := operand :: !fresh;
                          slots.(index) <- Bound operand;
                          next ())
                  | _ -> next ())
          in
          let* () = activate 0 parameters in
          let operands = List.rev !fresh in
          let* pending, activation = Runtime.preview callable operands in
          let* seal =
            match (omitted, activation) with
            | [], _ -> Ok None
            | _ :: _, Runtime.Complete_activation ->
                let completed = Runtime.next_stage callable pending in
                Ok
                  (Some
                     {
                       completed = { completed with frame = ref () };
                       used = Atomic.make false;
                     })
            | _ -> Error "an omission must complete its ordinary stage"
          in
          Ok { callable; seal; operands; pending; activation }

  let consumed = Error "omission preparation has already been consumed"

  let packet_frame prepared =
    match prepared.seal with
    | None -> Ok prepared.callable
    | Some seal -> if Atomic.get seal.used then consumed else Ok seal.completed

  let apply prepared =
    match prepared.seal with
    | None -> Runtime.apply prepared.callable prepared.operands
    | Some seal ->
        (* Claim before entering user code, also on failure or reentrancy. *)
        if Atomic.compare_and_set seal.used false true then
          Runtime.execute_frame seal.completed
        else consumed
end

module Provenance = struct
  type t = {
    source : Source.t;
    code_identity : string;
    stage_index : int;
    arguments : Runtime.slot Vector.t;
    captures : Runtime.capture Vector.t;
    history : Runtime.slot Vector.t Vector.t;
    activation_key : Runtime.activation_key;
  }

  let seal ~code_identity callable ~arguments ~history =
    {
      source = Runtime.authority callable;
      code_identity;
      stage_index = Runtime.stage_index callable;
      arguments;
      captures = Runtime.captures callable;
      history;
      activation_key = Runtime.activation_key callable;
    }

  let same_default (left : Source.default) (right : Source.default) =
    let same_identities left right =
      List.length left = List.length right
      && List.for_all2 Identity.equal left right
    in
    Identity.equal left.runtime_parameter right.runtime_parameter
    && Identity.equal left.source_binder right.source_binder
    && Identity.equal left.expression right.expression
    && same_identities left.capture_dependencies right.capture_dependencies
    && same_identities left.parameter_dependencies right.parameter_dependencies

  let default_belongs (parameter : Source.parameter) value =
    match parameter.Source.kind with
    | Source.Optional_parameter { default = Some expected; _ } ->
        same_default expected value.Runtime.activated_default
    | _ -> false

  let slots_shape entry stage arguments =
    match Source.stage_parameters entry.source stage with
    | Error _ -> false
    | Ok parameters -> (
        let parameters =
          List.filter
            (fun (p : Source.parameter) -> p.runtime_parameter <> None)
            parameters
        in
        List.length parameters = Vector.capacity arguments
        &&
        let check (parameter : Source.parameter) = function
          | Runtime.Pending -> true
          | Runtime.Bound operand -> (
              operand.Runtime.parameter = parameter
              &&
              match operand.Runtime.origin with
              | Runtime.Default_activated value ->
                  default_belongs parameter value
                  && value.Runtime.default_stage = stage
                  && Vector.count value.Runtime.default_arguments = stage + 1
                  && Vector.capacity value.Runtime.activated_captures
                     = List.length (Source.captures entry.source)
              | _ -> true)
        in
        try List.for_all2 check parameters (Vector.to_list arguments)
        with Invalid_argument _ -> false)

  let entry_root_consistent entry source =
    let exact_arguments stage =
      match Source.stage source stage with
      | Ok (Source.Arguments width) when stage = entry.stage_index ->
          width = Vector.capacity entry.arguments
      | Ok (Source.Unit_activation | Source.Administrative_zero)
        when stage = entry.stage_index ->
          Vector.capacity entry.arguments = 0
      | _ -> false
    in
    Source.equal entry.source source
    && Vector.count entry.arguments = Vector.capacity entry.arguments
    && Vector.count entry.history = entry.stage_index
    && Vector.count entry.captures = List.length (Source.captures source)
    && Vector.capacity entry.captures = Vector.count entry.captures
    && exact_arguments entry.stage_index
    && slots_shape entry entry.stage_index entry.arguments
    && List.for_all
         (fun (stage, arguments) -> slots_shape entry stage arguments)
         (List.mapi
            (fun stage arguments -> (stage, arguments))
            (Vector.to_list entry.history))

  let rec literal_equal left right =
    match (left, right) with
    | Runtime.Int left, Runtime.Int right -> left = right
    | Runtime.Bool left, Runtime.Bool right -> left = right
    | Runtime.Unit, Runtime.Unit | Runtime.Optional_none, Runtime.Optional_none
      ->
        true
    | Runtime.Optional_some left, Runtime.Optional_some right ->
        literal_equal left right
    | Runtime.Sub_path (left_field, left), Runtime.Sub_path (right_field, right)
      ->
        left_field = right_field && literal_equal left right
    | _ -> false

  let rec same_captures left right =
    match (left, right) with
    | [], [] -> true
    | ( Runtime.Immutable { identity = left_identity; contents = left }
        :: left_rest,
        Runtime.Immutable { identity = right_identity; contents = right }
        :: right_rest ) ->
        Identity.equal left_identity right_identity
        && literal_equal left right
        && same_captures left_rest right_rest
    | Runtime.Mutable left :: left_rest, Runtime.Mutable right :: right_rest ->
        left == right
        && Identity.equal
             (Runtime.cell_identity left)
             (Runtime.cell_identity right)
        && same_captures left_rest right_rest
    | _ -> false

  let same_activation left right =
    entry_root_consistent left left.source
    && entry_root_consistent right right.source
    && left.activation_key == right.activation_key
    && same_captures
         (Vector.to_list left.captures)
         (Vector.to_list right.captures)

  let rec same_history left right =
    match (left, right) with
    | [], [] -> true
    | left :: left_rest, right :: right_rest ->
        same_slots left right && same_history left_rest right_rest
    | _ -> false

  and same_slots left right =
    same_slot_list (Vector.to_list left) (Vector.to_list right)

  and same_slot_list left right =
    match (left, right) with
    | [], [] -> true
    | Runtime.Pending :: left_rest, Runtime.Pending :: right_rest ->
        same_slot_list left_rest right_rest
    | Runtime.Bound left :: left_rest, Runtime.Bound right :: right_rest ->
        same_operand left right && same_slot_list left_rest right_rest
    | _ -> false

  and same_operand left right =
    left.Runtime.parameter = right.Runtime.parameter
    &&
    match (left.Runtime.origin, right.Runtime.origin) with
    | Runtime.Default_activated left, Runtime.Default_activated right ->
        (* The stamp denotes one immutable evaluation with its entire snapshot.
           Traversing every earlier snapshot recursively would be exponential. *)
        Runtime.same_default_evaluation left right
        && literal_equal left.Runtime.activated_value
             right.Runtime.activated_value
    | Runtime.Default_activated _, _ | _, Runtime.Default_activated _ -> false
    | left_origin, right_origin ->
        left_origin = right_origin
        && literal_equal left.Runtime.value right.Runtime.value

  let equal left right =
    entry_root_consistent left left.source
    && entry_root_consistent right right.source
    && String.equal left.code_identity right.code_identity
    && Source.equal left.source right.source
    && left.stage_index = right.stage_index
    && same_activation left right
    && same_history (Vector.to_list left.history) (Vector.to_list right.history)
    && same_slots left.arguments right.arguments
end

module Emitter = struct
  type registration = Registration.t

  type packet = {
    provenance : Provenance.t;
    code_identity : string;
    owner : Owner.t;
    declaration : Identity.t;
    stage : Source.stage;
    stage_index : int;
    arguments : Runtime.slot Vector.t;
    captures : Runtime.capture Vector.t;
    argument_count : int;
    argument_capacity : int;
    capture_count : int;
    capture_capacity : int;
    argument_history : Runtime.slot Vector.t Vector.t;
    activation : Runtime.activation;
  }

  let register_code = Registration.make
  let code_identity (packet : packet) = packet.code_identity

  let matches_execution_frame (packet : packet) execution =
    packet.provenance.activation_key
    == Runtime.activation_key (Runtime.execution_self execution)

  let count_bound arguments =
    List.fold_left
      (fun count -> function
        | Runtime.Bound _ -> count + 1 | Runtime.Pending -> count)
      0 (Vector.to_list arguments)

  (* A genuine default sees complete earlier frames, all ordinary/present
     arguments, and only the previous defaults in this stage. Slots are
     persistent: no previously bound operand may be replaced. Later invocation
     stages are outside this snapshot. Do not recursively re-walk every prefix. *)
  let compatible_snapshot ~captures ~actual_roots stage default =
    let snapshot = default.Runtime.default_arguments in
    let rec frames index =
      match (Vector.get actual_roots index, Vector.get snapshot index) with
      | Ok actual, Ok previous when index < stage ->
          actual == previous && frames (index + 1)
      | Ok actual, Ok previous when Vector.count actual = Vector.count previous
        ->
          let reached = ref false in
          let check now then_ =
            match (now, then_) with
            | Runtime.Bound operand, Runtime.Pending -> (
                match operand.Runtime.origin with
                | Runtime.Default_activated current when current == default ->
                    reached := true;
                    true
                | Runtime.Default_activated _
                | Runtime.Optional_omitted_without_default ->
                    !reached
                | _ -> false)
            | Runtime.Bound operand, Runtime.Bound old -> operand == old
            | _ -> false
          in
          List.for_all2 check (Vector.to_list actual) (Vector.to_list previous)
          && !reached
      | _ -> false
    in
    default.Runtime.default_stage = stage
    && Vector.count snapshot = stage + 1
    && default.Runtime.activated_captures == captures
    && frames 0

  let make (registration : Registration.t) callable arguments activation =
    if
      not
        (Source.equal registration.function_source (Runtime.authority callable))
    then
      Error
        "generated code registration belongs to another typed source \
         declaration"
    else
      let expected_width =
        Source.runtime_width (Runtime.current_stage callable)
      in
      let argument_count = count_bound arguments in
      let argument_capacity = Vector.capacity arguments in
      let capture_count = Vector.count (Runtime.captures callable) in
      let capture_capacity = Vector.capacity (Runtime.captures callable) in
      if
        argument_count > expected_width
        || argument_capacity <> expected_width
        || Vector.count arguments <> expected_width
      then Error "packet actual extent/capacity differs from typed stage width"
      else if
        capture_count
        <> List.length (Source.captures (Runtime.authority callable))
        || capture_count <> capture_capacity
      then Error "invocation capture extents differ from typed lexical captures"
      else
        let expected_activation =
          if argument_count = expected_width then
            match Runtime.current_stage callable with
            | Source.Unit_activation | Source.Administrative_zero ->
                Runtime.Zero_activation
            | Source.Arguments _ -> Runtime.Complete_activation
          else
            Runtime.Partial_activation
              { supplied = argument_count; capacity = expected_width }
        in
        if activation <> expected_activation then
          Error "invocation count/capacity disagree with activation kind"
        else
          let provenance =
            Provenance.seal ~code_identity:registration.code_identity callable
              ~arguments
              ~history:(Runtime.argument_history callable)
          in
          if
            not
              (Provenance.entry_root_consistent provenance
                 registration.function_source)
          then
            Error "packet provenance is inconsistent with its immutable roots"
          else
            Ok
              {
                provenance;
                code_identity = registration.code_identity;
                owner = Source.owner (Runtime.authority callable);
                declaration = Source.declaration (Runtime.authority callable);
                stage = Runtime.current_stage callable;
                stage_index = Runtime.stage_index callable;
                arguments;
                captures = Runtime.captures callable;
                argument_count;
                argument_capacity;
                capture_count;
                capture_capacity;
                argument_history = Runtime.argument_history callable;
                activation;
              }

  let invoke registration callable operands =
    if
      List.exists
        (fun operand ->
          match Runtime.operand_origin operand with
          | Runtime.Default_activated _
          | Runtime.Optional_omitted_without_default ->
              true
          | _ -> false)
        operands
    then
      Error
        "an omission or evaluated default must travel with its sealed \
         preparation"
    else
      match Runtime.preview callable operands with
      | Error _ as error -> error
      | Ok (arguments, activation) ->
          make registration callable arguments activation

  let of_prepared registration prepared =
    Result.bind (Staging.packet_frame prepared) (fun frame ->
        make registration frame (Staging.pending prepared)
          (Staging.activation prepared))

  let validate_slots authority ~actual_roots ~captures index arguments
      ~completed =
    match Source.stage_parameters authority index with
    | Error _ as error -> error
    | Ok parameters ->
        let values = Vector.to_list arguments in
        let parameters =
          List.filter
            (fun (parameter : Source.parameter) ->
              parameter.Source.runtime_parameter <> None)
            parameters
        in
        if
          Vector.capacity arguments <> List.length parameters
          || Vector.count arguments <> List.length values
        then
          Error
            "argument root extent is not the exact current logical stage width"
        else if completed && count_bound arguments <> List.length parameters
        then Error "completed source history contains pending arguments"
        else
          let rec check pairs =
            match pairs with
            | [] -> Ok ()
            | (parameter, Runtime.Pending) :: rest -> (
                match parameter.Source.kind with
                | Source.Source_unit ->
                    Error "source-unit parameter acquired runtime storage"
                | _ -> check rest)
            | (parameter, Runtime.Bound operand) :: rest -> (
                let description =
                  match operand.Runtime.origin with
                  | Runtime.Default_activated default ->
                      Some default.Runtime.activated_default
                  | _ -> None
                in
                if
                  operand.Runtime.parameter <> parameter
                  || not
                       (Runtime.origin_valid parameter operand.Runtime.origin
                          description)
                then
                  Error
                    "packet source slot or operand origin differs from its \
                     typed declaration"
                else
                  match operand.Runtime.origin with
                  | Runtime.Optional_omitted_without_default
                    when operand.Runtime.value <> Runtime.Optional_none ->
                      Error
                        "explicit optional omission carries a non-absence value"
                  | Runtime.Default_activated default ->
                      if
                        operand.Runtime.value != default.Runtime.activated_value
                      then
                        Error
                          "bound default value differs from its genuine \
                           activation result"
                      else if
                        not
                          (compatible_snapshot ~captures ~actual_roots index
                             default)
                      then
                        Error
                          "default snapshot differs from its activation prefix"
                      else check rest
                  | _ -> check rest)
          in
          check (List.combine parameters values)

  let validate_history authority ~actual_roots ~captures history =
    let count = Vector.count history in
    let rec loop index =
      if index = count then Ok ()
      else
        match Vector.get history index with
        | Error _ as error -> error
        | Ok arguments -> (
            match
              validate_slots authority ~actual_roots ~captures index arguments
                ~completed:true
            with
            | Error _ as error -> error
            | Ok () -> loop (index + 1))
    in
    loop 0

  let validate (registration : Registration.t) (packet : packet) =
    let authority = registration.function_source in
    if
      (not (Provenance.entry_root_consistent packet.provenance authority))
      || not
           (String.equal packet.code_identity
              packet.provenance.Provenance.code_identity)
    then Error "packet provenance does not match its sealed source roots"
    else if not (String.equal registration.code_identity packet.code_identity)
    then Error "generated code identity differs from registration"
    else if not (Owner.equal (Source.owner authority) packet.owner) then
      Error "invocation owner differs from typed declaration"
    else if
      not (Identity.equal (Source.declaration authority) packet.declaration)
    then Error "invocation declaration differs from typed declaration"
    else
      match Source.stage authority packet.stage_index with
      | Error _ as error -> error
      | Ok exact_stage when exact_stage <> packet.stage ->
          Error "invocation stage differs from declaration"
      | Ok exact_stage -> (
          let count = count_bound packet.arguments in
          let capacity = Vector.capacity packet.arguments in
          if
            packet.argument_count <> count
            || packet.argument_capacity <> capacity
            || capacity <> Source.runtime_width exact_stage
          then Error "argument count/capacity/typed stage width mismatch"
          else if
            packet.capture_count <> Vector.count packet.captures
            || packet.capture_capacity <> Vector.capacity packet.captures
            || packet.capture_count <> List.length (Source.captures authority)
          then Error "capture count/capacity/typed layout mismatch"
          else if Vector.count packet.argument_history <> packet.stage_index
          then
            Error
              "source history does not end at the exact current logical stage"
          else
            let actual_roots =
              Vector.append packet.argument_history
                (Vector.of_list [ packet.arguments ])
            in
            match
              validate_history authority ~actual_roots ~captures:packet.captures
                packet.argument_history
            with
            | Error _ as error -> error
            | Ok () -> (
                match
                  validate_slots authority ~actual_roots
                    ~captures:packet.captures packet.stage_index
                    packet.arguments ~completed:false
                with
                | Error _ as error -> error
                | Ok ()
                  when not
                         (Array.for_all2 ( == ) packet.arguments
                            packet.provenance.arguments) ->
                    Error "argument cells differ from their sealed activation"
                | Ok () -> (
                    match
                      Runtime.validate_captures authority packet.captures
                    with
                    | Error _ as error -> error
                    | Ok () -> (
                        let argument_root =
                          Runtime.check_extent authority
                            ~stage:packet.stage_index ~kind:`Arguments ~count
                            packet.arguments
                        in
                        let capture_root =
                          Runtime.check_extent authority
                            ~stage:packet.stage_index ~kind:`Captures
                            ~count:packet.capture_count packet.captures
                        in
                        match (argument_root, capture_root) with
                        | (Error _ as error), _ | _, (Error _ as error) -> error
                        | Ok _, Ok _ ->
                            let expected_activation =
                              if count = capacity then
                                match packet.stage with
                                | Source.Unit_activation
                                | Source.Administrative_zero ->
                                    Runtime.Zero_activation
                                | Source.Arguments _ ->
                                    Runtime.Complete_activation
                              else
                                Runtime.Partial_activation
                                  { supplied = count; capacity }
                            in
                            if expected_activation <> packet.activation then
                              Error
                                "packet activation does not match actual bound \
                                 count"
                            else Ok ()))))

  let equal (registration : Registration.t) left right =
    match (validate registration left, validate registration right) with
    | (Error _ as error), _ | _, (Error _ as error) -> error
    | Ok (), Ok () -> Ok (Provenance.equal left.provenance right.provenance)

  (* Exercise the real validator against a damaged snapshot without exporting
     a packet constructor or letting a substituted packet escape. *)
  let validate_splice_for_test registration ~target ~donor ~index =
    Result.bind (Vector.get donor.arguments index) (fun slot ->
        Result.bind (Vector.replace target.arguments index slot)
          (fun arguments -> validate registration { target with arguments }))

  let forge_same_owner registration ~callable ~arguments =
    match invoke registration callable arguments with
    | Error _ as error -> error
    | Ok packet -> (
        (* Reuse equality intentionally excludes opaque or non-literal roots,
           even if both operands are the very same packet. *)
        match equal registration packet packet with
        | Ok true -> Ok packet
        | Ok false -> Error "forged roots failed immutable same-root validation"
        | Error _ as error -> error)
end

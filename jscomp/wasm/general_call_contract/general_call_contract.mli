(** A sealed, backend-neutral general call/layout model.

    This library does not parse source, infer types, read CMI/CMW, or emit ABI.
    An adapter must inspect the corresponding Typedtree/Lambda declaration before
    constructing authority. A raw name, tag, foreign value, or CMI identity alone
    never becomes callable. The private model's conclusions do not claim that an
    untrusted JavaScript value has been machine checked. *)

val schema_version : int

module Owner : sig
  type t = private { compilation_unit : string; typed_unit_evidence : string }

  val of_typed_unit :
    compilation_unit:string -> typed_unit_evidence:string -> (t, string) result

  (* [typed_unit_evidence] must describe the current typed unit, not just its name. *)
  val equal : t -> t -> bool
end

module Identity : sig
  type t = private { owner : Owner.t; stamp : int }

  val of_typed_binder : owner:Owner.t -> stamp:int -> (t, string) result

  (* Preserve an exact Typedtree/Lambda stamp; spelling alone is not an identity. *)
  val owner : t -> Owner.t
  val equal : t -> t -> bool
end

module Vector : sig
  type 'a t

  val empty : 'a t
  val of_list : 'a list -> 'a t
  val to_list : 'a t -> 'a list
  val count : 'a t -> int
  val capacity : 'a t -> int

  (* Actual persistent storage, not logical occupancy. Call slots use [Runtime.slot]
      instead of manufacturing a unit/value filler for an omitted argument. *)
  val get : 'a t -> int -> ('a, string) result
  val append : 'a t -> 'a t -> 'a t
  val take : 'a t -> int -> ('a t, string) result
  val drop : 'a t -> int -> ('a t, string) result
  val replace : 'a t -> int -> 'a -> ('a t, string) result
end

module Source : sig
  type label = Nolabel | Labelled of string | Optional of string
  type mutability = Immutable_capture | Mutable_capture
  type capture = private { identity : Identity.t; mutability : mutability }

  type default = private {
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

  type parameter = private {
    runtime_parameter : Identity.t option;
    label : label;
    kind : parameter_kind;
  }

  type stage = Arguments of int | Unit_activation | Administrative_zero
  type t

  val capture : Identity.t -> mutability -> capture

  val default :
    runtime_parameter:Identity.t ->
    source_binder:Identity.t ->
    expression:Identity.t ->
    capture_dependencies:Identity.t list ->
    parameter_dependencies:Identity.t list ->
    default

  (* [expression] identifies the actual Typedtree default expression. Dependencies
      are exact Typedtree identities for lexical captures and earlier parameters,
      in adapter-supplied order. Unsupported repeated dependencies are rejected,
      not silently normalized. Lambda control flow and reverse name lookup must
      never synthesize this evidence or choose a default. *)
  val ordinary :
    label:label -> runtime:Identity.t -> source_binder:Identity.t -> parameter

  val optional :
    label:string ->
    runtime:Identity.t ->
    source_binder:Identity.t ->
    ?default:default ->
    unit ->
    parameter

  val unit_parameter : unit -> parameter

  val make :
    owner:Owner.t ->
    declaration:Identity.t ->
    parameters:parameter list ->
    stages:stage list ->
    captures:capture list ->
    (t, string) result

  (* [Arguments n] consumes exactly [n] consecutive runtime parameters/source arrows.
      [Unit_activation] consumes no runtime parameters but one source arrow;
      [Administrative_zero] consumes neither. A nonzero source arrow is never inferred
      from a source parameter that has no runtime representation. *)
  val owner : t -> Owner.t
  val declaration : t -> Identity.t
  val parameters : t -> parameter list
  val captures : t -> capture list
  val stages : t -> stage list
  val source_arrow_count : t -> int
  val stage_count : t -> int
  val stage : t -> int -> (stage, string) result
  val stage_parameters : t -> int -> (parameter list, string) result
  val stages_after : t -> int -> stage list
  val stage_payload : stage -> [ `Arguments of int | `Unit | `Administrative ]
  val runtime_width : stage -> int
  val source_arrows : stage -> int
  val equal : t -> t -> bool
end

module Registration : sig
  type t = private { function_source : Source.t; code_identity : string }

  val make : Source.t -> code_identity:string -> (t, string) result
end

module Runtime : sig
  type activation_key

  type value = private
    | Int of int
    | Bool of bool
    | Unit
    | Optional_none
    | Optional_some of value
    | Sub_path of int * value
    | Cell_value of cell
    | Callable_value of callable
    | Foreign_opaque of string

  and cell
  and callable

  type capture = private
    | Immutable of { identity : Identity.t; contents : value }
    | Mutable of cell

  type operand_origin = private
    | Positional
    | Labelled_argument
    | Optional_present
    | Optional_omitted_without_default
    | Default_activated of default_value

  and default_value

  type operand

  val operand_origin : operand -> operand_origin
  val operand_value : operand -> value
  val operand_parameter : operand -> Source.parameter

  type slot = private Pending | Bound of operand

  type 'a root = private {
    root_frame : activation_key;
    root_owner : Owner.t;
    root_declaration : Identity.t;
    root_stage : int;
    root_kind : [ `Arguments | `Captures ];
    root_count : int;
    root_capacity : int;
    root_values : 'a Vector.t;
  }

  type execution = private {
    execution_self : callable;
    execution_stage : Source.stage;
    execution_arguments : value Vector.t;
    execution_captures : capture Vector.t;
    execution_stage_index : int;
  }

  type default_execution = private {
    default_self : callable;
    default_description : Source.default;
    default_pending : slot Vector.t;
    default_captures : capture Vector.t;
    default_stage_index : int;
  }

  type engine = {
    execute : execution -> (value, string) result;
    activate_default : default_execution -> (value, string) result;
  }

  type activation =
    | Zero_activation
    | Complete_activation
    | Partial_activation of { supplied : int; capacity : int }

  val int : int -> value
  val bool : bool -> value
  val unit : value
  val optional_none : value
  val optional_some : value -> value
  val foreign_opaque : string -> value
  val sub_path : int -> value -> value

  (* Mark the field route of an immutable tuple projection for the private equality
      model; [value] must contain only the selected payload, not a fabricated raw
      pointer. This is not a cast or a dynamic JavaScript representation test. *)
  val as_int : value -> (int, string) result
  val as_bool : value -> (bool, string) result
  val as_callable : value -> (callable, string) result

  (* Only an already checked callable is returned; a foreign opaque is never
      callable evidence. Mutable and immutable capture constructors retain distinct
      update/copy behavior. *)
  val callable_value : callable -> value
  val cell : Identity.t -> value -> cell
  val cell_value : cell -> value
  val cell_identity : cell -> Identity.t
  val read_cell : cell -> value
  val write_cell : cell -> value -> unit
  val immutable_capture : Identity.t -> value -> capture
  val mutable_capture : cell -> capture
  val capture_identity : capture -> Identity.t
  val capture_value : capture -> value
  val read_capture : callable -> Identity.t -> (value, string) result
  val write_capture : callable -> Identity.t -> value -> (unit, string) result

  val check_extent :
    Source.t ->
    stage:int ->
    kind:[ `Arguments | `Captures ] ->
    count:int ->
    'a Vector.t ->
    (unit, string) result

  (* Bounds only. This cannot seal a root or establish argument occupancy. *)
  val check_argument_root : callable -> slot root -> (unit, string) result
  val check_capture_root : callable -> capture root -> (unit, string) result

  val make :
    Source.t ->
    captures:capture list ->
    engine:engine ->
    (callable, string) result

  val authority : callable -> Source.t
  val stage_index : callable -> int
  val current_stage : callable -> Source.stage
  val supplied_count : callable -> int
  val pending : callable -> slot Vector.t
  val captures : callable -> capture Vector.t
  val argument_history : callable -> slot Vector.t Vector.t
  val argument_root : callable -> slot root
  val capture_root : callable -> capture root

  (* Persistent views, not constructors for the hidden mutable implementation. *)
  val positional_operands :
    callable -> value list -> (operand list, string) result

  val apply_positional : callable -> value list -> (value, string) result
  val execution_arguments : execution -> value Vector.t
  val execution_captures : execution -> capture Vector.t
  val execution_stage : execution -> Source.stage
  val execution_self : execution -> callable
  val execution_stage_index : execution -> int
  val execution_history : execution -> value Vector.t Vector.t
  val reenter_source : execution -> (callable, string) result

  (* Start a fresh invocation of the first source stage with the same checked
      authority, engine and shared captures but fresh pending/history and frame.
      A continuation must pass the original first-stage execution explicitly.
      It may do so during a checked implicit administrative transition. This
      neither reopens proposals nor publishes the administrative child. After
      an error or exception that execution cannot start another invocation. *)
  val enter_stage :
    execution ->
    next_stage:Source.t ->
    engine:engine ->
    (callable, string) result

  (* Propose the next typed step only while the parent callback is running.
     Return [callable_value proposal] to the runtime for checked handoff. Until
     then the proposal is inert; failure, exception or returning a different
     proposal leaves it inert permanently. A checked explicit residual remains
     reusable. An implicit administrative transition is taken only by the
     runtime and never grants public entry authority. History and capture views
     are snapshots, not evidence that handoff succeeded. *)
  val default_value : default_value -> value
  val default_description : default_value -> Source.default
  val same_default_evaluation : default_value -> default_value -> bool
  (* Evaluation identity only. Not authority to reuse a packet. *)

  val default_binding :
    default_execution -> Identity.t -> (value, string) result
end

module Staging : sig
  type argument =
    | Positional of Runtime.value
    | Labelled of string * Runtime.value
    | Optional of string * Runtime.value option

  (* Omission is typed source omission, not Lambda [None], a missing argument, or filler.
      Source label matching never grants arbitrary foreign callability. *)
  type t

  val prepare : Runtime.callable -> argument list -> (t, string) result

  (* [Optional (name, None)] means checked absence (including typechecker
     insertion), not an abstracted [Typedtree.Omitted] or a missing argument.
     A missing slot stays pending. Ambiguous labels and premature omissions fail.
     At saturation, defaults execute in declaration order during preparation,
     not when validating or applying the prepared call. Without a default the
     body receives [Optional_none] or [Optional_some payload]. With a default
     it receives the evaluated default or the explicit payload. A preparation
     containing omissions reserves one execution frame. Claiming it with
     [apply] consumes it before entering the body, including on error. Prepare
     again from the open entry to call again. Completed frames cannot
     be prepared, previewed or replayed. Projection routes are retained on
     operands, not in execution values, including inside [Optional_some]. *)
  val callable : t -> Runtime.callable
  val operands : t -> Runtime.operand list
  val pending : t -> Runtime.slot Vector.t
  val activation : t -> Runtime.activation
  val apply : t -> (Runtime.value, string) result
end

module Provenance : sig
  type t

  (* Only the internal packet sealer can construct this evidence. *)
  val entry_root_consistent : t -> Source.t -> bool
  val same_activation : t -> t -> bool
  val equal : t -> t -> bool
  (* Equality is only reuse evidence for the same checked activation. It is not
     semantic equivalence of arbitrary functions, an engine address test or a
     foreign import check. Re-evaluated defaults remain distinct even when their
     returned literals agree. *)
end

module Emitter : sig
  type registration = Registration.t

  type packet = private {
    provenance : Provenance.t;
    code_identity : string;
    owner : Owner.t;
    declaration : Identity.t;
    stage : Source.stage;
    stage_index : int;
    arguments : Runtime.slot Vector.t;
    (* [argument_capacity] is exactly the typed current-stage width and the
        persistent vector length; [argument_count] counts genuinely bound fields.
        [Pending] is metadata, never a runtime immed/u31 filler or a dense argument. *)
    captures : Runtime.capture Vector.t;
    argument_count : int;
    argument_capacity : int;
    capture_count : int;
    capture_capacity : int;
    argument_history : Runtime.slot Vector.t Vector.t;
    activation : Runtime.activation;
  }

  (* These functions describe invocations; they do not execute the body, lower
     OCaml or issue a Wasm call. [stage_index] is a source-stage position.
     [invoke] accepts checked, explicit operands of this exact frame. Omission
     and default evaluation must travel with the complete [of_prepared] input.
     [Zero_activation] has no packet arguments; [stage] distinguishes a unit
     source arrow from an administrative step. *)
  val register_code :
    Source.t -> code_identity:string -> (registration, string) result

  (* The future emitter resolves this exact identity to its own typed function index;
      equality of strings alone is not authority. *)
  val invoke :
    registration ->
    Runtime.callable ->
    Runtime.operand list ->
    (packet, string) result

  val of_prepared : registration -> Staging.t -> (packet, string) result

  (* Repeated previews of an unconsumed omission preparation describe the
     same reserved frame. Consumption precludes new packets, but does not
     invalidate immutable packets already produced. *)
  val matches_execution_frame : packet -> Runtime.execution -> bool

  (* Read-only frame identity, not an execution capability. An omission packet
     reserves the body's frame; explicit reusable inputs do not. *)
  val code_identity : packet -> string
  val validate : registration -> packet -> (unit, string) result
  val equal : registration -> packet -> packet -> (bool, string) result
  (* Conservative reuse test, not semantic equivalence. Both packets must
     validate against one registration and share an activation frame. Compare
     ordered logical slots, history, literal values and projection routes, exact
     mutable capture cells and default evaluation identities. Opaque values,
     functions and cells used as literal operands return false even for the
     same packet. This is not an import checker. *)

  val validate_splice_for_test :
    registration ->
    target:packet ->
    donor:packet ->
    index:int ->
    (unit, string) result
  (* Adversarial probe: run the validator on a slot substitution. Returns
     only the verdict, never a modified packet or an unsealed operand. *)

  val forge_same_owner :
    registration ->
    callable:Runtime.callable ->
    arguments:Runtime.operand list ->
    (packet, string) result
  (* Adversarial probe: require the normal invocation checks and a positive
     reuse test against the packet itself. No unchecked constructor is exposed. *)
end

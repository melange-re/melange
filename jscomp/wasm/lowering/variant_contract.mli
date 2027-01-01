open Melange_compiler_libs

(** Typed declaration evidence for the initial ordinary-variant pilot. This is
    not a Wasm/Cmw schema and contains no unresolved/any escape hatch. Ordinary
    variants are regular, public, non-GADT tuple-constructor declarations with
    at most [max_members] constructors, type parameters and tuple components.
    Boolean, monomorphic list and unit intrinsics are represented explicitly. *)
exception Error of string

val max_members : int

type t
type declaration
type constructor
type branch
type binding
type projection

type representation = Constant of int | Block of int

type origin =
  | Ordinary of { owner : string; owner_crc : Digest.t; type_uid : Types.Uid.t }
  | Boolean
  | List
  | Unit

val of_capture :
  current:Cmi_format.cmi_infos ->
  dependencies:Cmi_format.cmi_infos list ->
  Melange_wasm_capture.t -> (t, string) result

val of_typedtree :
  module_name:string ->
  local_declaration_uids:(Ident.t * Types.Uid.t) list ->
  local_pattern_annotations:Melange_wasm_capture.pattern_annotation list ->
  current:Cmi_format.cmi_infos ->
  dependencies:Cmi_format.cmi_infos list ->
  Typedtree.structure -> (t, string) result
(** [of_typedtree] retains this same source-boundary evidence for standalone
    real-CMI/CMT probes. Production adapters should use [of_capture], which also
    checks compilation-unit identity. Neither function invokes [Env.find_type]
    to choose a declaration. *)

val check_source : t -> (unit, string) result
(** Validate all constructors used by the retained Typedtree against their
    exact constructor UID, CMI declaration, physical partition and instantiated
    argument metadata. This does not claim that arbitrary simplified Lambda
    after simplification still corresponds one-to-one to source patterns. *)

val declaration_of_path :
  t -> owner:string -> instance:Types.type_expr -> Path.t ->
  (declaration, string) result
(** Resolve a checked declaration, including declarations with no ordinary
    constructor expression yet. [instance] must still be the same concrete
    [path]; this never calls [Env.find_type] or reinterprets an unrelated path. *)

val declaration_of_type :
  t -> owner:string -> Types.type_expr -> (declaration, string) result
(** Resolve a concrete [Tconstr] in the context of [owner]. Current-local source
    identities use their captured declaration UIDs. Serialized identities use
    [Ident.same]. Qualified external paths additionally require the requester's
    CRC to equal the selected provider's own CMI digest. Type variables,
    unresolved or ambiguous identities, aliases without a concrete ordinary
    declaration, and unsupported intrinsic types are errors. *)

val origin : declaration -> origin
val declaration_type : declaration -> Types.type_expr
val constructors : declaration -> constructor list
val component_count : constructor -> int
val component_types : constructor -> Types.type_expr list
val component_value_kind : constructor -> int -> (Lambda.value_kind, string) result
(** The [Typeopt.value_kind] derived from the substituted component [type_expr].
    This is intentionally distinct from the immediate/pointer annotation on
    [Pfield]. *)

val constructor_uid : constructor -> Types.Uid.t
val constructor_name : constructor -> string
(** Names are diagnostic and for checking compiler debug annotations against an
    already resolved constructor; they never select CMI declarations. *)

val constructor_representation : constructor -> representation
val source_type : binding -> Types.type_expr
val binder_identity : binding -> Ident.t
val binder_uid : binding -> Types.Uid.t
val source_value_kind : binding -> Lambda.value_kind
(** The exact source pattern binder's [Typeopt.value_kind], retained separately
    from the substituted component kind and the field's immediate/pointer kind. *)

val constant :
  t -> owner:string -> typ:Types.type_expr ->
  ordinal:int -> info:Lambda.pointer_info ->
  (constructor, string) result
(** Check an immediate constructor. Ordinary, list and unit intrinsics require
    exact [Pt_constructor] counts/names. Boolean requires [Pt_builtin_boolean] and the
    compiler's false/true ordinals. [Pt_na] is not ordinary-variant evidence. *)

val block :
  t -> owner:string -> typ:Types.type_expr ->
  Lambda.primitive -> field_count:int ->
  (constructor, string) result
(** Check a complete [Pmakeblock] primitive, including immutable ordinary/list
    constructor metadata, a complete [Some shape] equal to the components'
    [Typeopt.value_kind]s, the physical nonconstant tag, and the component count.
    Records, tuples, arrays, exceptions, modules and option blocks are distinct
    compiled representations and cannot enter this interface. *)

val constant_block :
  t -> owner:string -> typ:Types.type_expr ->
  tag:int -> info:Lambda.tag_info -> field_count:int ->
  (constructor, string) result
(** Constant constructor headers retain no runtime component-shape annotation;
    validate their tag, metadata and width independently of [block]. *)

val switch :
  t -> owner:string -> scrutinee_type:Types.type_expr ->
  Lambda.lambda_switch ->
  (branch list * branch list * Lambda.lambda option, string) result
(** The returned lists preserve Lambda's exact constant/block branch order, with
    the constructor supplied next to each action. The third result is the
    uninterpreted fallback, never an inferred extra constructor. Switch
    partitions, duplicate tags, bounds, optional names and declarations must
    agree. It rejects unsupported empty declarations rather than trapping a
    purported ordinary constructor. *)

val branch_tag : branch -> representation
val branch_constructor : branch -> constructor
val branch_action : branch -> Lambda.lambda

val list_if :
  t -> owner:string -> scrutinee_type:Types.type_expr ->
  scrutinee:Ident.t -> Lambda.lambda -> (branch * branch, string) result
(** Check the complete [Lifthenelse (Lvar scrutinee, nonempty, empty)] list
    discrimination produced by the pinned matcher, including its exact
    scrutinee identity. The result is [(nil, cons)] with the original actions;
    it is deliberately restricted to resolved [list] types. The caller must
    pass the actual simplified node, not a semantically convenient reordering. *)

val projection : constructor -> int -> (Types.type_expr, string) result
(** A physical block tag is only meaningful once [constructor] has been proved
    by [block], [constant_block], [switch], [list_if] or [source_constructor].
    Constant constructors and out-of-range component offsets are rejected. *)

val source_constructor :
  t -> instance:Types.type_expr -> Data_types.constructor_description ->
  (constructor, string) result
(** Resolve the concrete declaration by the exact [cstr_uid], then validate its
    CMI candidate and every Lambda-relevant description field. [instance] must
    be the actual Typedtree constructor expression's [exp_type] or pattern's
    [pat_type]. [cstr_res] and [cstr_args] are shared declaration descriptions,
    not its instantiated occurrence: using them alone can discard an int
    instance of ['a]. The CMI parameters are substituted using [instance], and
    per-constructor [Tconstr] paths must agree. Physical tags never locate a
    declaration by themselves. *)

val binder : t -> constructor -> Ident.t -> (binding, string) result
(** Recover a source-bound component using exact [Ident.same], source [Uid.t],
    selected constructor UID and checked component index. Retain the exact
    [Typeopt.value_kind] computed at that source pattern, separately from the
    substituted CMI field kind. Multiple source binders remain an error.
    [None]/absence is never converted into a wildcard or a tag-based guess. *)

val binding_constructor : binding -> constructor
val binding_component : binding -> int

val projected_constructor : projection -> constructor
val projected_component : projection -> int
val projected_kind : projection -> Lambda.immediate_or_pointer

val project_field :
  constructor -> scrutinee:Ident.t -> field:int ->
  metadata:Lambda.field_dbg_info -> Lambda.lambda ->
  (projection, string) result
(** Check a whole [Pfield (field, kind, Immutable, metadata)] applied to the
    exact [Lvar scrutinee]. [kind] must be [Typeopt.maybe_pointer_type] for the
    selected, substituted [type_expr]: in particular [Add of int] uses
    [Immediate], not [Pointer]. CMI ownership and component typing are carried by
    the already resolved abstract constructor. The caller supplies that
    constructor only after checking the scrutinee's identity and declaration;
    the field kind and physical offset cannot establish them independently. *)

val let_projection :
  t -> constructor -> scrutinee:Ident.t -> field:int -> metadata:Lambda.field_dbg_info ->
  Lambda.lambda -> (binding * projection, string) result
(** Check a constructor-field match argument emitted as an exact
    [Llet (Alias, Pgenval, ...)] whose RHS is the field projection above, then
    prove the binding identity by [Ident.same], captured source [Uid.t], its
    selected constructor UID and component index. It also checks the source
    binder's type agrees with the substituted CMI component. This surviving field binder
    is produced through [Matching.bind_check]/[Lambda.bind], which supplies
    [Pgenval] independently of [Typeopt.value_kind]. The latter is used by the
    separate [Matching.bind_alias] path and remains retained as source-pattern
    evidence, but is not a substitute for this Lambda annotation. A [Strict]
    binding is not proof of an alias. If simplification has inlined the source
    binder away this is explicit absence, never a wildcard. *)

val checked_switch :
  t -> owner:string -> scrutinee_type:Types.type_expr -> scrutinee:Ident.t ->
  Lambda.lambda -> (branch list * branch list * Lambda.lambda option, string) result
(** Check a whole [Lswitch (Lvar scrutinee, ...)]. This adds exact scrutinee
    identity to [switch]'s declaration/partition/name checks. *)

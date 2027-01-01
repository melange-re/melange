type callable_handle = { shape : typed_shape; engine : engine }
and opaque_handle = { opaque_name : string }
and value =
  | Int of int
  | Bool of bool
  | String of string
  | Block of { tag : int; fields : value array }
  | Mutable_block of { tag : int; fields : value array }
  | Array of { contract_version : int; fields : value array }
  | Cell of value ref
  | Callable of callable_handle
  | Opaque of opaque_handle
and engine = value list -> (value, string) result
and arg_label = Nolabel | Labelled of string | Optional of string
and typed_shape = {
  schema_version : int;
  source_labels : arg_label list option;
  optional_defaults : int;
  erased_optional_arguments : int;
  erased_local_variables : int;
  stages : int list;
  free_variable_order : string option;
  owner : string;
  calling_mode : string;
}
and observation = Unknown_observation | Typed_closure of typed_shape
and direct_call = { source_schema : int; width : int }
and guarded_closure = {
  descriptor_schema : int;
  contract_version : int;
  owner : string;
  generated_wasm_identity : string;
}
and array_descriptor = {
  descriptor_schema : int;
  contract_version : int;
  length : int;
}

exception Wrong_type of string
exception Out_of_bounds of int
exception Negative_index of int
exception Unresolved_guard
exception Unknown_callability
exception Unsupported_schema of { expected : int; actual : int }
exception Stage_error of string
exception Mismatch of string

let schema_version = 1
let int n = Int n
let bool b = Bool b
let string s = String s
let block ~tag fields = Block { tag; fields = Array.of_list fields }
let mutable_block ~tag fields = Mutable_block { tag; fields = Array.of_list fields }
let array ?(contract_version = schema_version) values =
  if contract_version <> schema_version then
    raise (Unsupported_schema { expected = schema_version; actual = contract_version });
  Array { contract_version; fields = Array.of_list values }
let cell v = Cell (ref v)
let opaque ~name = { opaque_name = name }
let as_int = function Int n -> n | _ -> raise (Wrong_type "int")
let as_bool = function Bool b -> b | _ -> raise (Wrong_type "bool")
let as_callable = function Callable c -> c | _ -> raise (Wrong_type "callable handle")

let check_schema actual =
  if actual <> schema_version then
    raise (Unsupported_schema { expected = schema_version; actual })

let check_index index length =
  if index < 0 then raise (Negative_index index);
  if index >= length then raise (Out_of_bounds index)

let field value ~tag ~index =
  match value with
  | Block b when b.tag = tag ->
      check_index index (Array.length b.fields); b.fields.(index)
  | Mutable_block b when b.tag = tag ->
      check_index index (Array.length b.fields); b.fields.(index)
  | Block _ | Mutable_block _ -> raise (Wrong_type "block tag")
  | _ -> raise (Wrong_type "ordinary block field")

let set_field value ~tag ~index replacement =
  match value with
  | Mutable_block b when b.tag = tag ->
      check_index index (Array.length b.fields); b.fields.(index) <- replacement
  | Mutable_block _ -> raise (Wrong_type "mutable block tag")
  | Block _ -> raise (Wrong_type "immutable block")
  | _ -> raise (Wrong_type "ordinary block field mutation")

let describe_array ~expected_version value =
  check_schema expected_version;
  match value with
  | Array a ->
      { descriptor_schema = schema_version; contract_version = a.contract_version;
        length = Array.length a.fields }
  | _ -> raise (Wrong_type "array descriptor")

let array_fields value =
  match value with Array a -> a.fields | _ -> raise (Wrong_type "array descriptor")

let checked_index ~expected_version ~descriptor value i =
  let fields = array_fields value in
  let observed = describe_array ~expected_version value in
  if descriptor <> observed then
    raise (Mismatch "array schema/version/length does not match actual value");
  check_index i (Array.length fields);
  fields.(i)

let index value i =
  ignore (describe_array ~expected_version:schema_version value);
  let fields = array_fields value in
  check_index i (Array.length fields); fields.(i)

let set_index value i replacement =
  ignore (describe_array ~expected_version:schema_version value);
  let fields = array_fields value in
  check_index i (Array.length fields); fields.(i) <- replacement

let read_cell = function Cell r -> !r | _ -> raise (Wrong_type "cell")
let write_cell value replacement =
  match value with Cell r -> r := replacement | _ -> raise (Wrong_type "cell")
let length = function
  | Array a -> Array.length a.fields
  | Block b -> Array.length b.fields
  | Mutable_block b -> Array.length b.fields
  | _ -> raise (Wrong_type "length")

module Callable = struct
  type t = callable_handle
  let to_value t = Callable t

  let valid_shape shape =
    check_schema shape.schema_version;
    if String.equal shape.owner "" then raise (Mismatch "missing local descriptor owner");
    if shape.optional_defaults < 0 || shape.erased_optional_arguments < 0 ||
       shape.erased_local_variables < 0 || List.exists (fun n -> n < 0) shape.stages
    then raise (Stage_error "negative descriptor metadata or stage")

  let of_observation observation engine =
    match observation with
    | Unknown_observation -> raise Unknown_callability
    | Typed_closure shape -> valid_shape shape; { shape; engine }

  let describe t = t.shape

  let of_direct_total_arrow observation engine =
    check_schema observation.source_schema;
    if observation.width <= 0 then
      raise (Stage_error "a source total arrow has a positive width");
    { shape = {
        schema_version; source_labels = None; optional_defaults = 0;
        erased_optional_arguments = 0; erased_local_variables = 0;
        stages = [ observation.width ]; free_variable_order = None;
        owner = "prevalidated-local-direct-declaration";
        calling_mode = "prevalidated local Typedtree total arrow; no foreign authority" };
      engine }

  let of_guarded_ml_closure observation guard engine =
    match observation with
    | Unknown_observation -> raise Unknown_callability
    | Typed_closure shape ->
        valid_shape shape;
        if guard.descriptor_schema <> schema_version ||
           guard.contract_version <> schema_version then
          raise (Unsupported_schema { expected = schema_version;
                                      actual = guard.contract_version });
        if not (String.equal guard.owner shape.owner) then
          raise (Mismatch "typed descriptor owner and guarded identity differ");
        if String.equal guard.generated_wasm_identity "" then raise Unresolved_guard;
        { shape; engine }

  let stages t = t.shape.stages

  let rec call callable supplied =
    match callable.shape.stages with
    | [] -> apply_result (callable.engine []) supplied
    | width :: remaining ->
        let count = List.length supplied in
        if count < width then
          let partial = {
            shape = { callable.shape with stages = (width - count) :: remaining };
            (* Immutable supplied prefix: partial applications never share an
               argument buffer or alter the original activation's metadata. *)
            engine = (fun next -> call callable (supplied @ next));
          } in
          Ok (Callable partial)
        else
          let consumed, extra = take width supplied in
          (match callable.engine consumed with
           | Error reason -> Error reason
           | Ok result ->
               (match remaining with
                | [] -> apply_result (Ok result) extra
                | _ ->
                    (match result with
                     | Callable next when next.shape.stages = remaining ->
                         apply_result (Ok result) extra
                     | _ -> Error "stage boundary requires a typed next callable")))

  and apply_result result extra =
    match result, extra with
    | Error reason, _ -> Error reason
    | Ok value, [] -> Ok value
    | Ok (Callable next), _ -> call next extra
    | Ok _, _ -> Error "overapplication to a non-callable result"

  and take wanted supplied =
    match wanted, supplied with
    | 0, rest -> [], rest
    | n, value :: rest ->
        let consumed, extras = take (n - 1) rest in
        value :: consumed, extras
    | _, [] -> invalid_arg "take: an arity was already checked"
end

let validate_transfer expected values =
  let supplied = List.length values in
  if expected <> supplied then
    raise (Mismatch (Printf.sprintf "transfer expected %d, supplied %d" expected supplied));
  values

(* This is deliberately not a source-label trust algorithm. Labels and default
   expressions need a Typedtree-to-Lambda adapter before this positional model. *)
let guarded_arrow = function
  | Typed_closure shape -> Callable.valid_shape shape; Ok ()
  | Unknown_observation -> raise Unknown_callability

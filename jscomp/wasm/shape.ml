(** Small, explicitly bounded provenance vocabulary shared by lowering and CMW.
    Non_function proves absence of a callable reachable immediately in a field;
    Arrow is the only callable proof. Unknown never acquires callable provenance. *)
type t =
  | Unknown
  | Non_function
  | Variable of int
  | Arrow of t * t
  | Tuple of t list
  | List of t
  | Array of t list
  | Record of (string * t) list

type value = {
  shape : t;
  stages : int list option;
  nested : nesting option;
}

and nesting =
  | Result of value
  | Fields of value list

let max_depth = 32
let max_fields = 16

let valid shape =
  let budget = ref 16384 in
  let rec visit depth shape =
    decr budget;
    if !budget < 0 then false
    else
      match shape with
      | Unknown | Non_function -> true
      | Variable n -> n >= 0 && n <= Stdlib.max_int lsr 1
      | Arrow (parameter, result) ->
          depth < max_depth && visit (succ depth) parameter && visit (succ depth) result
      | Tuple fields | Array fields ->
          depth < max_depth && List.length fields <= max_fields
          && List.for_all (visit (succ depth)) fields
      | List field -> depth < max_depth && visit (succ depth) field
      | Record fields ->
          depth < max_depth && List.length fields <= max_fields
          && List.for_all (fun (name, field) -> name <> "" && visit (succ depth) field) fields
  in
  visit 0 shape

(* Curried functions can repeat an arity at successive stages, and residual
   stage order is semantic rather than numeric sorting order. *)
let valid_stages stages =
  List.length stages <= max_fields && List.for_all (fun stage -> stage >= 0 && stage <= max_fields) stages

(* [nested] is physical evidence, not another CMI arrow interpretation.
   [Result] records the value produced after the current Lambda stage;
   [Fields] records immediate tuple/record/array/list projections. *)
let valid_value root =
  let budget = ref 16384 in
  let tick () = decr budget; !budget >= 0 in
  let rec visit_shape depth shape =
    if not (tick ()) then false
    else
      match shape with
      | Unknown | Non_function -> true
      | Variable n -> n >= 0 && n <= Stdlib.max_int lsr 1
      | Arrow (parameter, result) ->
          depth < max_depth && visit_shape (succ depth) parameter
          && visit_shape (succ depth) result
      | Tuple fields | Array fields ->
          depth < max_depth && List.length fields <= max_fields
          && List.for_all (visit_shape (succ depth)) fields
      | List field -> depth < max_depth && visit_shape (succ depth) field
      | Record fields ->
          depth < max_depth && List.length fields <= max_fields
          && List.for_all
               (fun (name, field) -> name <> "" && visit_shape (succ depth) field)
               fields
  and visit_value depth ({ shape; stages; nested } : value) =
    tick ()
    && visit_shape depth shape
    && Option.fold ~none:true ~some:valid_stages stages
    &&
      match nested with
      | None -> true
      | Some (Result body) ->
          (match shape with Arrow _ -> depth < max_depth && visit_value (succ depth) body | _ -> false)
      | Some (Fields fields) ->
          depth < max_depth && List.length fields <= max_fields
          && List.for_all (visit_value (succ depth)) fields
          &&
            match shape with
            | Tuple expected | Array expected -> List.compare_lengths expected fields = 0
            | Record expected -> List.compare_lengths expected fields = 0
            | List _ -> List.length fields = 2
            | Unknown | Non_function | Variable _ | Arrow _ -> false
  in
  visit_value 0 root

let encode shape =
  if not (valid shape) then invalid_arg "invalid or unbounded Wasm export shape";
  let u32 value tail =
    [ `Atom (value land 0xff); `Atom ((value lsr 8) land 0xff);
      `Atom ((value lsr 16) land 0xff); `Atom ((value lsr 24) land 0xff) ] @ tail
  in
  let rec body shape tail =
    match shape with
    | Unknown -> `Atom 0 :: tail
    | Non_function -> `Atom 1 :: tail
    | Variable id -> `Atom 2 :: u32 id tail
    | Arrow (parameter, result) -> `Atom 3 :: body parameter (body result tail)
    | Tuple items -> `Atom 4 :: fields items tail
    | List field -> `Atom 5 :: body field tail
    | Array items -> `Atom 6 :: fields items tail
    | Record entries -> `Atom 7 :: record entries tail
  and fields items tail =
    u32 (List.length items) (List.fold_right body items tail)
  and record entries tail =
    u32 (List.length entries)
      (List.fold_right (fun (name, field) tail -> `String name :: body field tail) entries tail)
  in
  body shape []

(* A fixture for the actual Typedtree -> Translmod observer; not compiler input
   accepted by the current Wasm emitter or a JS/native equivalence assertion. *)

type ordinary = Zero | One of int | Two of int * int

type _ gadt =
  | Integer : int -> int gadt
  | Exists : 'a * ('a -> int) -> int gadt
  | Witness : { value : 'a; view : 'a -> int } -> int gadt

type large = Large of
    int * int * int * int * int * int * int * int * int
  * int * int * int * int * int * int * int * int

let evaluate (type a) (witness : a gadt) : a -> int =
  match witness with
  | Integer _ -> Fun.id
  | Exists (value, view) -> fun _ -> view value
  | Witness { value; view } -> fun _ -> view value

let or_alias_guard value =
  match value with
  | (Zero | One (0 | 1)) as same -> (match same with Zero -> 0 | _ -> 1)
  | One ((n as alias) as also) when n > 2 ->
      let local = ref (alias + also) in
      local := !local + 1;
      !local
  | Two (n, _) -> n
  | _ -> -1

let labelled ?(offset = 3) ~x y () = fun z -> offset + x + y + z
let full_label = labelled ~x:1 2 () 4
let omitted_label = labelled ?offset:None ~x:1 2 () 4
let location_labeled ~(loc : int) ~x = loc + x
let reordered = location_labeled ~x:2 ~loc:3
let multi_stage x = fun y z -> x + y + z
let overapplied = multi_stage 1 2 3
let split = let p = multi_stage 1 in p 2 3
let large_value = Large (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17)
let ordinary_dispatch value =
  match value with
  | Zero -> -7
  | One n -> n
  | Two (a, b) -> a + b

(* Deliberately ordinary GADT declaration and branches, with no local abstract
   result. The observer distinguishes the source GADT type's constructor
   namespace from source-to-runtime capability on a functional executable. *)
let gadt_dispatch witness =
  match witness with
  | Integer n -> n + 1
  | Exists (contents, view) -> view contents + 1
  | Witness { value; view } -> view value + 1

let separate_or_aliases value =
  match value with
  | ((Zero | One (0 | 1) | Two (0, 0)) as shared) -> (match shared with Zero -> 0 | _ -> 1)
  | One ((n as first_alias) as second_alias) when n > 2 ->
      if first_alias = second_alias then n else -n
  | Two (head, tail) -> head - tail
  | _ -> -1

(* Exception cases in [match], not [try], make Translcore move each tuple
   component through a static continuation before dispatching value cases.
   These are control transfers, not calls to the source functions. *)
let exit_two_values left right =
  match (left, right) with
  | exception Exit -> -1
  | _ -> left + right

let exit_sixteen_values left right =
  match (left, right, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14) with
  | exception Exit -> -1
  | _ -> left + right

let exit_seventeen_values left right =
  match (left, right, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15) with
  | exception Exit -> -1
  | _ -> left + right

let optional_default ?(offset = 3) ~x y = offset + x + y
let optional_filled = optional_default ~offset:5 ~x:2 1
let optional_omitted = optional_default ~x:2 1
let sixteen_array = [| 1; 2; 3; 4; 5; 6; 7; 8; 9; 10; 11; 12; 13; 14; 15; 16 |]
let seventeen_array = [| 1; 2; 3; 4; 5; 6; 7; 8; 9; 10; 11; 12; 13; 14; 15; 16; 17 |]
let polymorphic = function `Plain | `Payload 0 -> 0 | `Payload n -> n
let lazy_value = lazy (1 + 2)

module Root = struct let root = 17 end
module Make (Arg : sig val n : int end) = struct
  let value = Arg.n + Root.root
end

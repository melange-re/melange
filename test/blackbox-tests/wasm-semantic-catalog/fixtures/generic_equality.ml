type tree = Leaf | Node of int * tree
type cell = mutable_value ref

and mutable_value = int

let fresh_pair () = (1, 2)
let first, second = (1, 2), fresh_pair ()
let ref_a : cell = ref 1
let ref_b : cell = ref_a
let ref_c : cell = ref 1

let trace = [| "same" = "same"; "same" = "different"; [ 1; 2 ] = [ 1; 2 ];
               [ 1; 2 ] = [ 1; 3 ]; Node (1, Leaf) = Node (1, Leaf);
               first = second; ref_a == ref_b; ref_a = ref_c; ref_a == ref_c |]

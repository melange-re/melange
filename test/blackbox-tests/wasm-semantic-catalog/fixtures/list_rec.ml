let rec length = function
  | [] -> 0
  | _ :: rest -> 1 + length rest

let rec append left right =
  match left with
  | [] -> right
  | head :: tail -> head :: append tail right

let trace = [| length (append [ 1; 2 ] [ 3; 4; 5 ]) |]

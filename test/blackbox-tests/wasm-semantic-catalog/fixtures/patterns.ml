type shape = Point | Circle of int | Rect of int * int

let classify shape =
  match shape with
  | Point -> 0
  | Circle (0 | 1) -> 1
  | Circle radius when radius > 10 -> 3
  | Circle _ -> 2
  | Rect (width, height) when width = height -> 4
  | Rect _ -> 5

let trace =
  [| classify Point; classify (Circle 0); classify (Circle 2);
     classify (Circle 11); classify (Rect (4, 4)); classify (Rect (4, 5)) |]

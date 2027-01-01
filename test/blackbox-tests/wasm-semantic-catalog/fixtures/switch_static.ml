type opcode = Halt | Push of int | Jump of int | Dup | Add

let rec drop count values =
  if count <= 0 then values else match values with [] -> [] | _ :: rest -> drop (count - 1) rest

let rec execute stack code pc steps =
  match code with
  | [] -> stack
  | instruction :: rest ->
      if steps = 0 then stack else
      match instruction with
      | Push n -> execute (n :: stack) rest (pc + 1) (steps - 1)
      | Dup -> (match stack with x :: xs -> execute (x :: x :: xs) rest (pc + 1) (steps - 1) | [] -> [])
      | Add -> (match stack with a :: b :: xs -> execute (a + b :: xs) rest (pc + 1) (steps - 1) | _ -> [])
      | Jump target -> execute stack (drop target code) target (steps - 1)
      | Halt -> stack

let decode n =
  match n with
  | 0 -> Halt | 1 -> Push 40 | 2 -> Dup | 3 -> Add | 4 -> Jump 0 | _ -> Push n

let rec integers start stop =
  if start > stop then [] else start :: integers (start + 1) stop

let switch_dense = function
  | 0 -> 10 | 1 -> 11 | 2 -> 12 | 3 -> 13 | 4 -> 14 | 5 -> 15 | _ -> 0

let trace =
  [| switch_dense 0; switch_dense 3; switch_dense 5; switch_dense 9;
     (match execute [] [ decode 1; decode 2; decode 3; decode 0 ] 0 8 with x :: _ -> x | _ -> -1);
     List.length (integers 1 4) |]

(* OCaml translates this cyclic data definition through an internal
   Lfunction[] activation thunk.  It is not a source unit -> ... closure and
   must not enter the ordinary one-argument closure dispatch convention. *)
let rec cyclic = 0 :: 1 :: (2 + 3) :: cyclic
let head = match cyclic with head :: _ -> head | [] -> -1
let second = match cyclic with _ :: second :: _ -> second | _ -> -1
let third = match cyclic with _ :: _ :: third :: _ -> third | _ -> -1
let closes = match cyclic with _ :: _ :: _ :: rest -> rest == cyclic | _ -> false

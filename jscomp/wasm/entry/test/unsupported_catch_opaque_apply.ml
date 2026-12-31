(* A simplified match uses a static exception join.  Its non-callable body must
   not disappear merely because the handler is a supported source function. *)
let contents = ref 0
let add_three x y z = x + y + z

let choose_through_catch (flag : int) =
  match flag with 0 -> Obj.magic !contents | _ -> add_three

let apply_static_join () = choose_through_catch 0 1 2 3

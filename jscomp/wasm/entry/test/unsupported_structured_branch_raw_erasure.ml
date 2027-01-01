let functions : (int -> int) array = [| (fun x -> x + 1); (fun x -> x + 2) |]
let attack flag =
  let raw : Obj.t =
    if flag then Obj.repr 0 else Obj.repr functions
  in
  Obj.set_field raw 0 (Obj.repr 0)
let corrupt = attack false
(* Runnable callable-array projection is outside the tuple/record/list
   projection subset; the raw branch mutation itself must be rejected. *)
let after = functions

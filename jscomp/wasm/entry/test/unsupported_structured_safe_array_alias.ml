let functions : (int -> int) array = [| (fun x -> x + 1); (fun x -> x + 2) |]
let safe_alias : int array = Obj.magic functions
let corrupt = safe_alias.(0) <- 0
(* Runnable callable-array projection is outside the tuple/record/list
   projection subset.  Keep this alias probe focused on the unsafe mutation;
   the original authentic callable array remains an observable export. *)
let after = functions

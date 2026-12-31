(* All alternatives need independent callable provenance.  The third arm also
   ensures inference continues after a complete-stage mismatch in earlier arms. *)
let contents = ref 0
let add_three x y z = x + y + z
let via_first x = add_three (10 + x)

let choose (flag : int) =
  if flag = 0 then add_three else if flag = 1 then via_first else Obj.magic !contents

let apply_hidden () = choose 2 1 2 3

let derived = Z.f (Z.make_ref 3).contents
let same_identity = Z.cycle == Z.cycle_tail
let caught = try Z.raise_shared 7 with Z.E n -> n
let reraised =
  try
    (try Z.raise_shared 8 with Z.E n -> raise (Z.E (n + 1)))
  with Z.E n -> n
let mutated = Z.add 4
let cycle_observation = Z.use_cycle ()
let () = Z.x := !Z.x + 1
let after_assignment = !Z.x
let rethrow_identity = Z.same_rethrow ()
module Alias = Z
let alias_cell = Alias.x

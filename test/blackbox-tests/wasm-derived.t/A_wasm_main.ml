let derived = Z_wasm_shared.f (Z_wasm_shared.make_ref 3).contents
let same_identity = Z_wasm_shared.cycle == Z_wasm_shared.cycle_tail
let caught = try Z_wasm_shared.raise_shared 7 with Z_wasm_shared.E n -> n
let reraised =
  try
    (try Z_wasm_shared.raise_shared 8 with Z_wasm_shared.E n -> raise (Z_wasm_shared.E (n + 1)))
  with Z_wasm_shared.E n -> n
let mutated = Z_wasm_shared.add 4
let cycle_observation = Z_wasm_shared.use_cycle ()
let () = Z_wasm_shared.x := !Z_wasm_shared.x + 1
let after_assignment = !Z_wasm_shared.x
let rethrow_identity = Z_wasm_shared.same_rethrow ()
module Alias = Z_wasm_shared
let alias_cell = Alias.x

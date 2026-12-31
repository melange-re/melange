module B_alias = B_reexport

let left = try B_alias.forwarded () with exn -> if B_alias.matches exn then 1 else 0
let right = try C_reexport.forwarded () with exn -> if C_reexport.matches exn then 1 else 0
let dense_left = B_alias.dense 3
let dense_right = C_reexport.dense 4
let cell_left = B_alias.cell
let cell_right = C_reexport.cell

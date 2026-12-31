module B_alias = B_reexport
module C_alias = C_reexport

let left =
  try B_alias.forwarded () with exn ->
    if B_alias.matches exn then 1 else 0
let right =
  try C_alias.forwarded () with exn ->
    if C_alias.matches exn then 1 else 0
let dense_left = B_alias.dense 3
let dense_right = C_alias.dense 4
let cell_left = B_alias.cell
let cell_right = C_alias.cell

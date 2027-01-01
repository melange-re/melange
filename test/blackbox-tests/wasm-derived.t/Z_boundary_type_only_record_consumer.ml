let value =
  let identity (cell : Z_boundary_external_types.flat) = cell in
  let cell = identity { left = 5; right = 6 } in
  cell.left <- 7;
  cell.left + cell.right

let mutate_local (pair : Z_boundary_external_record.flat) = pair.x <- 1
let local_before = Z_boundary_external_record.pair.x
let () = mutate_local Z_boundary_external_record.pair
let local_after = Z_boundary_external_record.pair.x
let mutate_global (pair : Z_boundary_external_record.flat) = pair.x <- 2
let () = mutate_global Z_boundary_external_record.pair
let global_after = Z_boundary_external_record.pair.x

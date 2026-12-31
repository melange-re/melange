module Origin = Z_shared_root

let forwarded () : int =
  try Origin.throw_shared () with exn -> raise exn
let matches candidate = Origin.same_exception candidate
let dense = Origin.dense
let cell = Origin.shared_cell

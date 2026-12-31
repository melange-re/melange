let forwarded () : int =
  try Z_shared_root.throw_shared () with exn -> raise exn

let matches candidate = Z_shared_root.same_exception candidate
let dense n = Z_shared_root.dense n
let cell = Z_shared_root.shared_cell

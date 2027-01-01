let attack flag =
  let raw : Obj.t =
    if flag then Obj.repr 0 else Obj.repr Z_structured_provider.tuple_functions
  in
  Obj.set_field raw 1 (Obj.repr 0)
let () = attack false
let observed = (snd Z_structured_provider.tuple_functions) 3 4

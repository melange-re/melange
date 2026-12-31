let before = (snd Z_structured_provider.tuple_functions) 3
let corrupt =
  Obj.set_field (Obj.repr Z_structured_provider.tuple_functions) 1 (Obj.repr (ref 0))
let after = (snd Z_structured_provider.tuple_functions) 3

let raw = Obj.repr Z_structured_provider.tuple_functions
let alias = raw
let corrupt = (Obj.magic alias : Obj.t array).(1) <- Obj.repr (ref 0)
let observed = (snd Z_structured_provider.tuple_functions) 3 4

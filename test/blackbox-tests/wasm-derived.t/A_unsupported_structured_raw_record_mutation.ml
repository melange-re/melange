let raw = Obj.repr Z_structured_provider.record_function
let corrupt = Obj.set_field raw 0 (Obj.repr (ref 0))
let observed = Z_structured_provider.record_function.call 3 4

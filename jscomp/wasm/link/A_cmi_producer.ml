let apply () = Z_cmi_producer.add 20 22
let through_partial () = Z_cmi_producer.partial 32
let staged () = Z_cmi_producer.return_add 5 6 7
let applied_result = apply ()
let partial_result = through_partial ()
let staged_result = staged ()

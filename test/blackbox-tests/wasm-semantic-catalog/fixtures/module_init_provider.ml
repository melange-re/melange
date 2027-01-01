let mutable_start = ref 10
let label = ref "init"
let () = mutable_start := !mutable_start + 1; label := "ready"
let provider_trace = (!mutable_start, !label)

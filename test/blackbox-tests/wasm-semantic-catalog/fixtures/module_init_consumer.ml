let observed_at_init = !Module_init_provider.mutable_start
let () = Module_init_provider.mutable_start := !Module_init_provider.mutable_start + 5
let trace = (observed_at_init, !Module_init_provider.mutable_start, Module_init_provider.provider_trace)

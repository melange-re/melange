  $ bash run_source.sh > derived.log 2>&1 || { cat derived.log; exit 1; }
  $ grep -F 'trusted-artifact-manifest units=2 root=A_wasm_main' derived.log
trusted-artifact-manifest units=2 root=A_wasm_main
  $ grep -F 'JS_AND_CMJ_UNCHANGED' derived.log
JS_AND_CMJ_UNCHANGED
  $ grep -F 'SOURCE_CMW_AND_WASM_DETERMINISTIC' derived.log
SOURCE_CMW_AND_WASM_DETERMINISTIC
  $ grep -F 'METADATA_VALID source_acceptance=false' derived.log
METADATA_VALID source_acceptance=false instantiation=[Z_wasm_shared;A_wasm_main] initialization=[Z_wasm_shared;A_wasm_main]
  $ grep -oF 'COMPOSITION_GENERATED source_acceptance=false hashes_in_host_preflight=true' derived.log
COMPOSITION_GENERATED source_acceptance=false hashes_in_host_preflight=true
  $ grep -o '"status":"real-source-bounded-composition-observed"' derived.log | wc -l | tr -d ' '
2
  $ grep -F '"root_order":["Z_wasm_shared","A_wasm_main"]' derived.log
"root_order":["Z_wasm_shared","A_wasm_main"]
"root_order":["Z_wasm_shared","A_wasm_main"]
  $ tail -1 derived.log
DEDICATED_REAL_SOURCE_TESTS_DONE
  $ bash run_forward.sh > forward-derived.log 2>&1 || { cat forward-derived.log forward-compiler.log; exit 1; }
  $ grep -F 'trusted-artifact-manifest units=4 root=A_forward' forward-derived.log
trusted-artifact-manifest units=4 root=A_forward
  $ grep -F 'METADATA_VALID source_acceptance=false' forward-derived.log
METADATA_VALID source_acceptance=false instantiation=[Z_shared_root;B_reexport;C_reexport;A_forward] initialization=[Z_shared_root;B_reexport;C_reexport;A_forward]
  $ grep -o '"status":"forward-source-bounded-composition-observed"' forward-derived.log | wc -l | tr -d ' '
2
  $ grep -F '"dense":[301,401]' forward-derived.log
"dense":[301,401]
  $ tail -1 forward-derived.log
FORWARD_SOURCE_TESTS_DONE

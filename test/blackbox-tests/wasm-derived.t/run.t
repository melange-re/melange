  $ bash run_source.sh > derived.log 2>&1 || { cat derived.log compiler-driver.log; exit 1; }
  $ grep -cF 'trusted-artifact-manifest units=2 root=A_wasm_main' derived.log
  7
  $ grep -F 'JS_AND_CMJ_UNCHANGED' derived.log
  JS_AND_CMJ_UNCHANGED
  $ grep -F 'SOURCE_CMW_AND_WASM_DETERMINISTIC' derived.log
  SOURCE_CMW_AND_WASM_DETERMINISTIC
  $ grep -cF 'METADATA_VALID source_acceptance=false' derived.log
  3
  $ grep -coF 'COMPOSITION_GENERATED source_acceptance=false hashes_in_host_preflight=true' derived.log
  3
  $ grep -o '"status":"real-source-bounded-composition-observed"' derived.log | wc -l | tr -d ' '
  2
  $ grep -F '{"status":"real-source-bounded-composition-observed","values":[5,1,7,9,5,1,6,11],"shared_cycle_identity":true,"shared_mutable_alias_identity":true,"idempotent":true,"root_order":["Z_wasm_shared","A_wasm_main"]}' derived.log
  {"status":"real-source-bounded-composition-observed","values":[5,1,7,9,5,1,6,11],"shared_cycle_identity":true,"shared_mutable_alias_identity":true,"idempotent":true,"root_order":["Z_wasm_shared","A_wasm_main"]}
  {"status":"real-source-bounded-composition-observed","values":[5,1,7,9,5,1,6,11],"shared_cycle_identity":true,"shared_mutable_alias_identity":true,"idempotent":true,"root_order":["Z_wasm_shared","A_wasm_main"]}
  $ grep -F 'TARGETED-REJECTION: inconsistent canonical root global export' derived.log
  TARGETED-REJECTION: inconsistent canonical root global export
  $ grep -F 'TARGETED-REJECTION: unit A_wasm_main lacks imported native tag signature unit_root' derived.log
  TARGETED-REJECTION: unit A_wasm_main lacks imported native tag signature unit_root
  $ grep -F 'TARGETED-REJECTION: incompatible compiler revisions' derived.log
  TARGETED-REJECTION: incompatible compiler revisions
  $ tail -1 derived.log
  DEDICATED_REAL_SOURCE_TESTS_DONE
  $ bash run_functions.sh > functions-derived.log 2>&1 || { cat functions-derived.log; exit 1; }
  $ grep -F '{"observed":[16,6,26,16,16,26,6],"stage_join_javascript_reference":true}' functions-derived.log
  {"observed":[16,6,26,16,16,26,6],"stage_join_javascript_reference":true}
  $ grep -F 'FUNCTION_STRUCTURED_AND_STAGE_JOIN_REPEATED_IDENTITY_OK' functions-derived.log
  FUNCTION_STRUCTURED_AND_STAGE_JOIN_REPEATED_IDENTITY_OK
  $ grep -F 'FUNCTION_STRUCTURED_AND_STAGE_JOIN_NODE_BUN_DONE' functions-derived.log
  FUNCTION_STRUCTURED_AND_STAGE_JOIN_NODE_BUN_DONE
  $ grep -F 'FUNCTION_TYPED_EXTERNAL_RECORD_NODE_BUN_OK' functions-derived.log
  FUNCTION_TYPED_EXTERNAL_RECORD_NODE_BUN_OK
  $ grep -F 'FUNCTION_BOUNDARY_REAL_CMW_RESULT_REJECTION_AND_UNCHANGED_CAPTURE_OK' functions-derived.log
  FUNCTION_BOUNDARY_REAL_CMW_RESULT_REJECTION_AND_UNCHANGED_CAPTURE_OK
  $ tail -1 functions-derived.log
  FUNCTION_BOUNDARY_REAL_CMW_RESULT_REJECTION_AND_UNCHANGED_CAPTURE_OK
  $ bash run_forward.sh > forward-derived.log 2>&1 || { cat forward-derived.log forward-compiler.log; exit 1; }
  $ grep -F 'trusted-artifact-manifest units=4 root=A_forward' forward-derived.log
  trusted-artifact-manifest units=4 root=A_forward
  $ grep -F 'METADATA_VALID source_acceptance=false' forward-derived.log
  METADATA_VALID source_acceptance=false instantiation=[Z_shared_root;B_reexport;C_reexport;A_forward] initialization=[Z_shared_root;B_reexport;C_reexport;A_forward]
  $ grep -o '"status":"forward-source-bounded-composition-observed"' forward-derived.log | wc -l | tr -d ' '
  2
  $ grep -F '{"status":"forward-source-bounded-composition-observed","left":1,"right":1,"dense":[301,401],"shared_cell_identity":true,"forwarded_tag_identity":true,"initialization_order":["Z_shared_root","B_reexport","C_reexport","A_forward"]}' forward-derived.log
  {"status":"forward-source-bounded-composition-observed","left":1,"right":1,"dense":[301,401],"shared_cell_identity":true,"forwarded_tag_identity":true,"initialization_order":["Z_shared_root","B_reexport","C_reexport","A_forward"]}
  {"status":"forward-source-bounded-composition-observed","left":1,"right":1,"dense":[301,401],"shared_cell_identity":true,"forwarded_tag_identity":true,"initialization_order":["Z_shared_root","B_reexport","C_reexport","A_forward"]}
  $ tail -1 forward-derived.log
  FORWARD_SOURCE_TESTS_DONE

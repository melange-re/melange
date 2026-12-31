let direct_unit = Z_function_provider.const_fn ()
let direct_unary = Z_function_provider.unary 4
let direct_binary = Z_function_provider.binary 3 4
let imported_binary_partial =
  let pending = Z_function_provider.binary 5 in
  pending 6
let imported_f16_prefix =
  let pending = Z_function_provider.f16 1 2 3 4 5 6 7 8 in
  pending 9 10 11 12 13 14 15 16
let tuple_unary = (fst Z_function_provider.tuple_functions) 7
let tuple_binary = (snd Z_function_provider.tuple_functions) 7 8
let record_result = Z_function_provider.record_function.call 7 8
let list_result =
  match Z_function_provider.function_list with
  | fn :: _ -> fn 9
  | [] -> 0
let nested_result =
  let pending = Z_function_provider.nested 1 in
  pending 2 3
let shared_alias_identity =
  if Z_function_provider.shared_nested == Z_function_provider.shared_nested_alias then 1 else 0
let recursive_result =
  let pending = Z_function_provider.make_recursive 0 in
  pending 5
let mutual_even =
  let even, _ = Z_function_provider.make_mutual 0 in
  even 2
let mutual_odd =
  let _, odd = Z_function_provider.make_mutual 0 in
  odd 2
let shared_nested_result =
  let first = Z_function_provider.shared_nested 1 2 in
  let second = Z_function_provider.shared_nested_alias 3 4 in
  (first * 100) + second
let rethrow_result = Z_function_provider.rethrow_shared ()

(* These direct constants and results sit beyond source export 16 in the
   provider. Reading them independently rejects a spurious 16-name cap. *)
let imported_multilevel_result = Z_function_provider.multilevel_result
let imported_isolated_stage_result = Z_function_provider.isolated_stage_result
let imported_const_value = Z_function_provider.const_value


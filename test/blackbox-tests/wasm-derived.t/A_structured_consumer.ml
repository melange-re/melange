let tuple_unary = (fst Z_structured_provider.tuple_functions) 7
let tuple_direct = (snd Z_structured_provider.tuple_functions) 7 8
let tuple_partial =
  let pending = (snd Z_structured_provider.tuple_functions) 7 in
  pending 8
let imported_tuple_partial = Z_structured_provider.tuple_pending 4
let record_direct = Z_structured_provider.record_function.call 7 8
let record_partial =
  let pending = Z_structured_provider.record_function.call 7 in
  pending 8
let list_direct =
  match Z_structured_provider.function_list with
  | fn :: _ -> fn 7 8
  | [] -> 0
let list_partial =
  match Z_structured_provider.function_list with
  | fn :: _ -> let pending = fn 7 in pending 8
  | [] -> 0
let activation_result =
  let direct = Z_structured_provider.activation_nested 4 5 in
  let pending = Z_structured_provider.activation_nested 4 in
  let partial = pending 5 in
  let overstaged =
    let apply f x = f x in
    apply Z_structured_provider.activation_nested 4 5
  in
  let shared = Z_structured_provider.activation_nested == Z_structured_provider.activation_alias in
  if Z_structured_provider.tuple_binary_identity && shared && direct = 10 && partial = 10 && overstaged = 10 then
    direct + partial + overstaged
  else -1
let nested_result =
  let pending = Z_structured_provider.nested 1 in
  pending 2 3
let shared_first = Z_structured_provider.shared_nested 1 2
let shared_second = Z_structured_provider.shared_nested_alias 3 4
let shared_alias_identity =
  if Z_structured_provider.shared_nested == Z_structured_provider.shared_nested_alias then 1 else 0
let recursive_result =
  let pending = Z_structured_provider.make_recursive 0 in
  pending 5
let mutual_even =
  let even, _ = Z_structured_provider.make_mutual 0 in
  even 2
let mutual_odd =
  let _, odd = Z_structured_provider.make_mutual 0 in
  odd 2

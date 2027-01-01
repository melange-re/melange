let overflow = max_int + 1
let multiplication = 1073741824 * 4
let division_by_zero = try ignore (1 / 0); 0 with Division_by_zero -> 1
let trace = [| overflow; multiplication; division_by_zero; min_int; max_int |]

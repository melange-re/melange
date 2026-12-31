let rec loop_and n = n > 0 && loop_and (n - 1)
let rec loop_or n = n <= 0 || loop_or (n - 1)
let observed_and = loop_and 100000
let observed_or = loop_or 100000
let stop_and = loop_and 0
let stop_or = loop_or 0
let direct_and n = n > 0 && n > 1
let direct_or n = n <= 0 || n > 1
let observed_direct_and = direct_and 1
let observed_direct_or = direct_or 1
let opposite_direct_and = direct_and (-1)
let opposite_direct_or = direct_or (-1)
let positive_direct_and = direct_and 2
let positive_direct_or = direct_or 2

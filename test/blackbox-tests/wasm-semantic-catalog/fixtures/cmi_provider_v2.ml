type owned = { left : int; other : float }
let value = { left = 1; other = 2.0 }
let answer record = record.left + int_of_float record.other

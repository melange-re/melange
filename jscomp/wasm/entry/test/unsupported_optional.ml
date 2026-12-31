let optional ?(x = 1) y = (x * 100) + y
let result = optional 4
let supplied = optional ~x:3 4

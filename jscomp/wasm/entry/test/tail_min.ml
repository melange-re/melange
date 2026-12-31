let rec countdown n = if n <= 0 then 0 else countdown (n - 1)
let observed = countdown 100000

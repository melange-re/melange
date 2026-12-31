let x = ref 1
let add n = x := !x + n; !x
let observed = add 4

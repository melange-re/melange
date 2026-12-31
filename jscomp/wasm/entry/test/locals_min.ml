let x = ref 10
let parameter_let (n : int) : int = let temporary = ref n in !temporary
let many n =
  let a00 = ref n in
  let a01 = ref !a00 in
  let a02 = ref !a01 in
  let a03 = ref !a02 in
  let a04 = ref !a03 in
  let a05 = ref !a04 in
  let a06 = ref !a05 in
  let a07 = ref !a06 in
  let a08 = ref !a07 in
  let a09 = ref !a08 in
  let a10 = ref !a09 in
  let a11 = ref !a10 in
  let a12 = ref !a11 in
  let a13 = ref !a12 in
  let a14 = ref !a13 in
  let a15 = ref !a14 in
  let a16 = ref !a15 in
  !x + !a16
let parameter_result = parameter_let 23
let many_result = many 1
let loop_result =
  let total = ref 0 in
  for index = 1 to 3 do total := !total + index done;
  !total
let while_result =
  let value = ref 0 in
  while !value < 4 do value := !value + 1 done;
  !value

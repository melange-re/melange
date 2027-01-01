let loops limit =
  let total = ref 0 in
  for i = 0 to limit do
    total := !total + i
  done;
  for i = limit downto 0 do
    total := !total - i
  done;
  let iterations = ref 0 in
  while !total = 0 && !iterations < 3 do
    total := !total + !iterations;
    iterations := !iterations + 1
  done;
  !total, !iterations

let up, iterations = loops 5
let trace = [| up; iterations |]

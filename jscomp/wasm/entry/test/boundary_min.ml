let rec loop_let n =
  let next = n - 1 in
  if n <= 0 then 42 else loop_let next

let rec loop_switch n = match n land 7 with
| 0 -> if n <= 0 then 42 else loop_switch (n - 1)
| 1 -> loop_switch (n - 1)
| 2 -> loop_switch (n - 1)
| 3 -> loop_switch (n - 1)
| 4 -> loop_switch (n - 1)
| 5 -> loop_switch (n - 1)
| 6 -> loop_switch (n - 1)
| 7 -> loop_switch (n - 1)
| _ -> loop_switch (n - 1)
let loop_let_observed = loop_let 100000
let loop_switch_observed = loop_switch 100000
let lsr_observed = (-1 lsr 1) >= 0
let lsr_value = -65536 lsr 1
let endpoint_up () =
  let count = ref 0 in
  for _ = 1073741823 to 1073741823 do count := !count + 1 done;
  !count
let endpoint_down () =
  let count = ref 0 in
  for _ = -1073741824 downto -1073741824 do count := !count + 1 done;
  !count
let endpoint_up_observed = endpoint_up ()
let endpoint_down_observed = endpoint_down ()

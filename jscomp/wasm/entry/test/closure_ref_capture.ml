let read, bump =
  let value = ref 0 in
  let read_value () = !value in
  let bump_value () =
    value := !value + 1;
    !value
  in
  read_value, bump_value

let before = read ()
let bumped = bump ()
let after = read ()

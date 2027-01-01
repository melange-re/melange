let combine ?(offset=1) ~left ~right () = left + right + offset
let labelled ~first ~second = first - second
let partial = combine ~left:10 ~right:20 ()
let full_default = combine ~left:2 ~right:3 ()
let full_explicit = combine ~offset:10 ~left:2 ~right:3 ()

let trace = [| partial; full_default; full_explicit; labelled ~second:4 ~first:10 |]

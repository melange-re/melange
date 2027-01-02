let optional_default first ?(increment = first + 9) finish =
  first + increment + finish

let optional_absent ?flag first =
  match flag with Some true -> first + 1 | _ -> first

let labelled_optional ~first ?increment ~last =
  match increment with
  | Some value -> first + value + last
  | None -> first + last

let present = optional_default 3 ~increment:8 5
let omitted = optional_default 3 5
let absent_value = optional_absent ?flag:None 17
let absent_omitted = optional_absent 17
let absent_supplied = optional_absent ~flag:true 17
let label_omitted = labelled_optional ~first:3 ?increment:None ~last:5
let label_delivered = labelled_optional ~first:1 ~increment:7 ~last:10
let label_waiting = labelled_optional ~first:3 ~last:5
let label_completed = label_waiting ~increment:9
let label_stage = labelled_optional ~first:3
let label_call = label_stage ?increment:(Some 9) ~last:5
let capture = ref 10
let defaults = ref 0

let capture_default first
    ?(increment =
      incr defaults;
      !capture + first) finish =
  first + increment + finish

let capture_omitted = capture_default 3 5
let capture_present = capture_default 3 ~increment:8 5

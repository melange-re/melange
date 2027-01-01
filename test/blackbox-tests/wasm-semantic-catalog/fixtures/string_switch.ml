let command = function
  | "start" -> 1
  | "stop" -> 2
  | "pause" -> 3
  | "restart" -> 4
  | _ -> 0

let trace = [| command "start"; command "stop"; command "pause"; command "restart"; command "other" |]

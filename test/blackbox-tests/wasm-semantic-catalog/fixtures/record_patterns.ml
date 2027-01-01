type account = {
  name : string;
  balance : int;
  flags : int * bool;
  history : int list;
}

let project account =
  match account with
  | { name = ("root" | "admin") as name; balance; flags = enabled, true; _ }
    when balance >= 0 -> String.length name + balance + enabled
  | { name; balance = (0 | -1); _ } -> String.length name
  | { history = first :: _; _ } -> first
  | _ -> -100

let trace =
  [| project { name = "root"; balance = 2; flags = 3, true; history = [] };
     project { name = "nobody"; balance = 0; flags = 0, false; history = [] };
     project { name = "old"; balance = -2; flags = 0, false; history = [ 7 ] };
     project { name = "empty"; balance = -2; flags = 0, false; history = [] } |]

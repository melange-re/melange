module M = struct exception Local of int end
exception Payload of string * int

let classify f = try f () with
  | M.Local n -> n + 10
  | Payload ("x", n) -> n + 20
  | Invalid_argument _ -> 30
  | _ -> 40

let trace =
  [| classify (fun () -> raise (M.Local 2));
     classify (fun () -> raise (Payload ("x", 3)));
     classify (fun () -> invalid_arg "x");
     classify (fun () -> 7) |]

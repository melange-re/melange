type semantic_case = { category : string; name : string; run : unit -> string }

let text reason = reason
let integer name computation = {
  category = "numeric"; name;
  run = (fun () -> text (string_of_int (computation ())))
}
let boolean category name computation = {
  category; name;
  run = (fun () -> text (string_of_bool (computation ())))
}
let sentence name computation = {
  category = "string"; name;
  run = (fun () -> text (String.escaped (computation ())))
}

let cell = ref 0
let counted_float = lazy (incr cell; 1.5)
let counted_int = lazy (incr cell; 5)
let alias = counted_int
let distinct = lazy (cell := !cell + 2; 5)
let array = [| "same" |]
let array_copy = Array.copy array

let cases = [
  integer "native-int-overflow" (fun () -> max_int + 1);
  integer "division" (fun () -> (-7) / 2);
  integer "remainder" (fun () -> (-7) mod 2);
  sentence "float-format" (fun () -> Printf.sprintf "%.12g" (1.0 +. (1.0 /. 3.0)));
  boolean "numeric" "boxed-float-equal" (fun () -> Float.of_int 17 = 17.0);
  boolean "numeric" "boxed-float-physical" (fun () -> Float.of_int 17 == 17.0);
  boolean "string" "different-string-structural" (fun () -> String.of_seq (List.to_seq [ 's'; 'a'; 'm'; 'e' ]) = "same");
  sentence "nul-and-byte" (fun () -> "\000\255");
  { category = "lazy"; name = "memoization-count"; run = fun () ->
        cell := 0; ignore (Lazy.force counted_float); ignore (Lazy.force counted_float);
        text (string_of_int !cell ^ ":" ^ string_of_float (Lazy.force counted_float)) };
  boolean "lazy" "shared-identity" (fun () -> alias == counted_int);
  boolean "lazy" "distinct-values-structural" (fun () -> alias = distinct);
  { category = "lazy"; name = "force-count-int"; run = fun () ->
        cell := 0; ignore (Lazy.force counted_int); ignore (Lazy.force counted_int);
        ignore (Lazy.force alias); text (string_of_int !cell) };
  boolean "equality" "array-shared-identity" (fun () -> array == array_copy);
  boolean "equality" "array-structural" (fun () -> array = array_copy);
  boolean "equality" "aliased-mutation" (fun () ->
        let a = [| 0 |] in let b = a in b.(0) <- 17; a.(0) = 17);
]

let () = List.iter (fun c ->
      let result = try c.run () with exception_ -> "<exception:" ^ Printexc.to_string exception_ ^ ">" in
      Printf.printf "%s:%s=%s\n" c.category c.name result) cases

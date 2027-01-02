let bad input pos message =
  let expected =
    "scanf: bad input at char number " ^ string_of_int pos ^ ": " ^ message
  in
  match Scanf.unescaped input with
  | _ -> failwith "expected Scanf.Scan_failure"
  | exception Scanf.Scan_failure msg -> Mt.Eq (expected, msg)

let () =
  Mt.from_pair_suites __MODULE__
    [
      ("empty", fun () -> Mt.Eq ("", Scanf.unescaped ""));
      ( "escaped bytes",
        fun () ->
          let s = String.init 256 Char.chr in
          Mt.Eq (s, Scanf.unescaped (String.escaped s)) );
      ( "numeric escapes",
        fun () -> Mt.Eq ("ABCD", Scanf.unescaped {|\065\o102\x43\u{44}|}) );
      ( "line continuation",
        fun () -> Mt.Eq ("foobar", Scanf.unescaped "foo\\\n   bar") );
      ("trailing input", fun () -> bad {|a"b|} 3 "end of input not found");
      ( "missing closing quote",
        fun () ->
          bad "abc\\" 6
            "scanning of a String failed: premature end of file occurred before end of token" );
      ("invalid escape", fun () -> bad {|\q|} 2 "illegal escape character 'q'");
      ( "invalid decimal escape",
        fun () -> bad {|\999|} 4 {|bad character decimal encoding \999|} );
      ( "invalid octal escape",
        fun () -> bad {|\o777|} 5 {|bad character octal encoding \o777|} );
      ( "invalid Unicode scalar",
        fun () -> bad {|\u{D800}|} 8 "D800 is not a Unicode scalar value" );
    ]

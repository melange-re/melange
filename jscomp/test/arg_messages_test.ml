let specs =
  Arg.
    [
      ("-n", Int ignore, "count");
      ("-mode", Symbol ([ "a"; "b" ], ignore), " mode");
      ("-hidden", Unit (fun () -> raise (Bad "invalid choice")), "");
    ]

let usage =
  {|usage
  -n count
  -mode {a|b} mode
  -help  Display this list of options
  --help  Display this list of options
|}

let parse args =
  let argv = Array.of_list ("tool" :: args) in
  match Arg.parse_argv ~current:(ref 0) argv specs ignore "usage" with
  | () -> failwith "expected Arg.Help or Arg.Bad"
  | exception Arg.Help s -> Ok s
  | exception Arg.Bad s -> Error s

let bad args message =
  Mt.Eq (Error ("tool: " ^ message ^ ".\n" ^ usage), parse args)

let () =
  Mt.from_pair_suites __MODULE__
    [
      ("usage", fun () -> Mt.Eq (usage, Arg.usage_string specs "usage"));
      ("help", fun () -> Mt.Eq (Ok usage, parse [ "--help" ]));
      ("unknown", fun () -> bad [ "-x" ] "unknown option '-x'");
      ("missing", fun () -> bad [ "-n" ] "option '-n' needs an argument");
      ( "wrong",
        fun () ->
          bad [ "-n"; "x" ] "wrong argument 'x'; option '-n' expects an integer" );
      ("user error", fun () -> bad [ "-hidden" ] "invalid choice");
    ]

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ cat > dune <<'DUNE'
  > (ocamllex classic captures)
  > (melange.emit (target out) (emit_stdlib false) (libraries melange))
  > DUNE
  $ cat > classic.mll <<'ML'
  > rule token = parse
  >   | ['a'-'z']+ { Lexing.lexeme lexbuf }
  > ML
  $ cat > captures.mll <<'ML'
  > rule token = parse
  >   | (['a'-'z']+ as word) ['0'-'9']+ { word }
  > ML
  $ cat > run.ml <<'ML'
  > let check f =
  >   try Js.log (f ()) with Failure msg -> Js.log msg
  > let () =
  >   check (fun () -> float_of_string "0");
  >   check (fun () -> float_of_string "nan");
  >   check (fun () -> float_of_string "bad");
  >   List.iter (fun token ->
  >     check (fun () -> token (Lexing.from_string "abc123"));
  >     check (fun () -> token (Lexing.from_string "!")))
  >     [Classic.token; Captures.token]
  > ML
  $ dune build @melange 2>build.log || { cat build.log; exit 1; }

Count the errors constructed by the runtime, including any discarded on success.

  $ cat > count.js <<'JS'
  > let failures = 0;
  > globalThis.Error = new Proxy(Error, {
  >   apply(target, receiver, args) {
  >     if (args[0] === "Failure") failures++;
  >     return Reflect.apply(target, receiver, args);
  >   }
  > });
  > process.on("exit", () => console.log("Failures constructed:", failures));
  > JS
  $ node -r ./count.js _build/default/out/run.js
  0
  NaN
  float_of_string
  abc
  lexing: empty token
  abc
  lexing: empty token
  Failures constructed: 3

A short-circuiting body must still receive evaluated arguments.

  $ . ./setup.sh
  $ echo 'let both a b = a && b' > helper.ml
  $ cat > input.ml <<'EOF'
  > let both a b = a && b
  > let either a b = a || b
  > let apply f x y = f x y
  > let tick s = print_endline s; true
  > let () =
  >   ignore (both false (tick "and"));
  >   ignore (either true (tick "or"));
  >   ignore ((fun a b -> b && a) (tick "flipped") false);
  >   ignore (apply both false (tick "apply"));
  >   ignore (Helper.both false (tick "imported"));
  >   ignore ((fun _ -> ()) (tick "unused"));
  >   (try ignore (both false (raise Exit)) with Exit -> print_endline "raised");
  >   let r = ref 0 in
  >   let bump () = r := 10; 1 in
  >   let add x = bump () + x in
  >   print_int (add !r); print_newline ()
  > EOF
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (target out) (libraries melange) (compile_flags :standard --mel-cross-module-opt))' > dune
  $ dune build @melange
  $ ocamlc -o input.exe helper.ml input.ml
  $ ./input.exe
  and
  or
  flipped
  apply
  imported
  unused
  raised
  1
  $ node _build/default/out/input.js
  and
  or
  flipped
  apply
  imported
  unused
  raised
  1

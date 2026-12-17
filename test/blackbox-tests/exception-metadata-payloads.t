Only fields supplied by the exception payload should participate in equality,
even when they share names with JavaScript Error properties.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange) (module_systems (commonjs js) (esm mjs)))' > dune
  $ cat > run.ml <<'ML'
  > exception E of { name : string; message : string; stack : string; cause : int }
  > let make name message stack cause = E { name; message; stack; cause }
  > let () =
  >   let e = make "n" "m" "s" 1 in
  >   let caught = try raise (make "n" "m" "s" 1) with exn -> exn in
  >   assert (caught = e && Hashtbl.hash caught = Hashtbl.hash e);
  >   assert (Failure "same" = Failure "same");
  >   Js.log4 (caught = make "x" "m" "s" 1) (caught = make "n" "x" "s" 1)
  >           (caught = make "n" "m" "x" 1) (caught = make "n" "m" "s" 2)
  > ML
  $ dune build @melange
  $ node _build/default/out/run.js
  false false false false
  $ node _build/default/out/run.mjs
  false false false false

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange))' > dune
  $ cat > run.ml <<'ML'
  > let check name x y =
  >   let nested x = Hashtbl.seeded_hash 42 [| x |] in
  >   Js.log3 name (Hashtbl.hash x = Hashtbl.hash y) (nested x = nested y)
  > let () =
  >   check "fractions" 0.25 0.5;
  >   check "low bit" 1.5 1.5000000000000002;
  >   check "zero" 0. (-0.);
  >   check "nan" nan (-.nan)
  > ML
  $ dune build @melange
  $ node _build/default/out/run.js
  fractions false false
  low bit false false
  zero true true
  nan true true

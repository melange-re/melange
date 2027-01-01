An exported OCaml function should see the same JavaScript receiver when
called directly and when passed as a value.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > lib.ml <<'ML'
  > let[@inline never] f x = x + [%mel.raw {|(this === undefined ? 0 : 100)|}]
  > ML
  $ melc -ppx melppx -o lib.js lib.ml
  $ cat > run.ml <<'ML'
  > let[@inline never] through f x = f x
  > let run x = Lib.f x, through Lib.f x
  > ML
  $ melc -ppx melppx -I . -o run.js run.ml
  $ sed -n '/^function run(/,/^}/p' run.js
  function run(x) {
    return [
      Curry._1(Lib.f, x),
      through(Lib.f, x)
    ];
  }
  $ node -e 'console.log(require("./run.js").run(42))'
  [ 42, 42 ]

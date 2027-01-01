Calling the initialized field should not pass M as the receiver. The
callback saved during initialization calls the same function unbound.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > run.ml <<'ML'
  > module rec M : sig
  >   val f : int -> int
  >   val saved : int -> int
  > end = struct
  >   let saved = M.f
  >   let f x = x + [%mel.raw {|(this === undefined ? 0 : 100)|}]
  > end
  > let run x = M.f x, M.saved x
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function run(/,/^}/p' run.js
  function run(x) {
    return [
      Curry._1(M.f, x),
      Curry._1(M.saved, x)
    ];
  }
  $ node -e 'console.log(require("./run.js").run(42))'
  [ 42, 42 ]

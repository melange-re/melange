Both paths should pass one unit argument, including the call through
the field updated during initialization.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > run.ml <<'ML'
  > module rec M : sig
  >   val f : unit -> int
  >   val saved : unit -> int
  > end = struct
  >   let saved = M.f
  >   let f () = [%mel.raw {|arguments.length|}]
  > end
  > let run () = M.f (), M.saved ()
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function run(/,/^}/p' run.js
  function run(param) {
    return [
      Curry._1(M.f, undefined),
      Curry._1(M.saved, undefined)
    ];
  }
  $ node -e 'console.log(require("./run.js").run())'
  [ 1, 1 ]

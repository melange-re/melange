A unary OCaml function can observe whether the caller passed undefined or
omitted the argument. An arrow in a local helper inherits its arguments,
while a regular JavaScript function has its own.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > lib.ml <<'ML'
  > let[@inline never] f () = [%mel.raw {|arguments.length|}]
  > ML
  $ melc -ppx melppx -o lib.js lib.ml
  $ cat > run.ml <<'ML'
  > let[@inline never] local () = [%mel.raw {|arguments.length|}]
  > let[@inline never] nested () =
  >   let[@inline never] f () = [%mel.raw {|(() => arguments.length)()|}] in
  >   f ()
  > let[@inline never] own () = [%mel.raw {|(function () { return arguments.length })()|}]
  > let[@inline never] through f = f ()
  > let run () = local (), through local, Lib.f (), through Lib.f,
  >   nested (), through nested, own ()
  > ML
  $ melc -ppx melppx -I . -o run.js run.ml
  $ sed -n '/^function run(/,/^}/p' run.js
  function run(param) {
    return [
      Curry._1(local, undefined),
      through(local),
      Curry._1(Lib.f, undefined),
      through(Lib.f),
      Curry._1(nested, undefined),
      through(nested),
      own()
    ];
  }
  $ node -e 'console.log(...require("./run.js").run())'
  1 1 1 1 1 1 0

A detached hasOwnProperty throws. A method call on Lib instead finds its
own export. Inlining the forwarder should not change the result.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > lib.ml <<'ML'
  > type test = string -> bool
  > external has : test = "Object.prototype.hasOwnProperty"
  > let forward x = has x
  > ML
  $ melc -ppx melppx --mel-cross-module-opt -o lib.js lib.ml
  $ sed -n '/Object.prototype.hasOwnProperty/p' lib.js
  const forward = Curry.__1(Object.prototype.hasOwnProperty);
  $ cat > run.ml <<'ML'
  > let[@inline never] through f x = f x
  > let direct () = try Lib.forward "forward" with _ -> false
  > let detached () = try through Lib.forward "forward" with _ -> false
  > ML
  $ melc -ppx melppx -I . --mel-cross-module-opt -o run.js run.ml
  $ sed -n '/return .*"forward"/p' run.js
      return Curry._1(Object.prototype.hasOwnProperty, "forward");
      return through(Lib.forward, "forward");
  $ node -e 'const m = require("./run.js"); console.log(m.direct(), m.detached())'
  false false
  $ melc -ppx melppx -I . --mel-no-cross-module-opt -o run.js run.ml
  $ sed -n '/return .*"forward"/p' run.js
      return Lib.forward("forward");
      return through(Lib.forward, "forward");
  $ node -e 'const m = require("./run.js"); console.log(m.direct(), m.detached())'
  true false

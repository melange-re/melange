Passing hasOwnProperty as a function value should not give it
Object.prototype as its receiver when the helper is inlined.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > run.ml <<'ML'
  > type test = string -> bool
  > external has : test = "Object.prototype.hasOwnProperty"
  > let apply (f : test) s = f s
  > let inlined () = try apply has "toString" with _ -> false
  > let detached () = let k = has in try apply k "toString" with _ -> false
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/return .*"toString"/p' run.js
      return Curry._1(Object.prototype.hasOwnProperty, "toString");
      return Curry._1(k, "toString");
  $ node -e 'const m = require("./run.js"); console.log(m.inlined(), m.detached())'
  false false

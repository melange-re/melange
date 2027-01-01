A callback can observe the arity check. Compare the same JavaScript
function passed through a typed helper and a polymorphic one.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > let typed (k : int -> int) x = k x
  > let poly k x = k x
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function typed(/,/^}/p' run.js
  function typed(k, x) {
    return Curry._1(k, x);
  }
  $ node <<'JS'
  > const m = require("./run.js");
  > let reads = 0;
  > const f = Object.defineProperty(x => x + reads, "length", {
  >   get() { ++reads; return 1; }
  > });
  > console.log(m.typed(f, 42), reads);
  > reads = 0;
  > console.log(m.poly(f, 42), reads);
  > JS
  43 1
  43 1

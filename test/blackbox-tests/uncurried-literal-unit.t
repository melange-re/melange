With a known arity, the same literal unit syntax calls either a thunk
or a unary function. Only the thunk should receive no arguments.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > type 'a unary = ('a -> int [@u])
  > let zero (k : (unit -> int [@u])) = k () [@u]
  > let one (k : unit unary) = k () [@u]
  > let variable (k : unit unary) (u : unit) = k u [@u]
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function zero(/,/^}/p; /^function one(/,/^}/p' run.js
  function zero(k) {
    return k();
  }
  function one(k) {
    return k();
  }
  $ node <<'JS'
  > const m = require("./run.js");
  > function count() { return arguments.length; }
  > console.log(m.zero(count), m.one(count), m.variable(count, undefined));
  > JS
  0 0 1

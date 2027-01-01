Compile the provider once. Object.prototype.toString has length zero
and distinguishes a null receiver from an undefined one. Recompiling only
the client should not change the receiver.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ cd _build/default/out
  $ cat > lib.ml <<'ML'
  > type callback = int -> string
  > let[@inline always] call (k : callback) x = k x
  > ML
  $ melc -ppx melppx --mel-cross-module-opt -o lib.js lib.ml
  $ cat > run.ml <<'ML'
  > external to_string : Lib.callback = "Object.prototype.toString"
  > let run () = Lib.call to_string 42
  > ML
  $ melc -ppx melppx -I . --mel-cross-module-opt -o run.js run.ml
  $ sed -n '/^function call(/,/^}/p' lib.js
  function call(k, x) {
    return Curry._1(k, x);
  }
  $ sed -n '/Object.prototype.toString/p' run.js
    return Curry._1(Object.prototype.toString, 42);
  $ node -e 'console.log(require("./run.js").run())'
  [object Null]
  $ melc -ppx melppx -I . --mel-no-cross-module-opt -o run.js run.ml
  $ sed -n '/Object.prototype.toString/p' run.js
    return Lib.call(Object.prototype.toString, 42);
  $ node -e 'console.log(require("./run.js").run())'
  [object Null]

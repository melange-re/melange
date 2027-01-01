Compile the provider once. Object.prototype.toString has length zero
and distinguishes a null receiver from an undefined one. Recompiling only
the client should not change the receiver.

  $ . ./setup.sh
  $ cat > lib.ml <<'ML'
  > type callback = int -> string
  > let[@inline always] call (k : callback) x = k x
  > ML
  $ melc -ppx melppx --mel-cross-module-opt -o lib.js lib.ml
  $ cat > run.ml <<'ML'
  > external to_string : Lib.callback = "Object.prototype.toString"
  > let run x = Lib.call to_string x
  > ML
  $ melc -ppx melppx -I . --mel-cross-module-opt -o run.js run.ml
  $ sed -n '/^function call(/,/^}/p' lib.js
  function call(k, x) {
    return Curry._1(k, x);
  }
  $ sed -n '/Object.prototype.toString/p' run.js
  const run = Curry.__1(Object.prototype.toString);
  $ node -e 'console.log(require("./run.js").run(42))'
  [object Null]
  $ melc -ppx melppx -I . --mel-no-cross-module-opt -o run.js run.ml
  $ sed -n '/Object.prototype.toString/p' run.js
    return Lib.call(Object.prototype.toString, x);
  $ node -e 'console.log(require("./run.js").run(42))'
  [object Null]

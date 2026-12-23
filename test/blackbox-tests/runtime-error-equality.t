Structural equality in both operand orders, with identical CommonJS and ESM results.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js) (module_systems (commonjs js) (esm mjs)))' > dune
  $ cat > run.ml <<'ML'
  > let equal a b = a = b
  > exception E of int
  > let exn = E 1
  > ML
  $ dune build @melange
  $ node --input-type=module <<'JS'
  > import assert from "node:assert/strict";
  > import { equal as cjs, exn } from "./_build/default/out/run.js";
  > import { equal as esm } from "./_build/default/out/run.mjs";
  > function check(label, a, b) {
  >   const result = [cjs(a, b), cjs(b, a)];
  >   assert.deepEqual([esm(a, b), esm(b, a)], result);
  >   console.log(label, ...result);
  > }
  > const err = new Error("a"), symbol = Symbol("a");
  > const caused = n => new Error("a", {cause: [n]});
  > check("message", err, new Error("b"));
  > check("name", err, new TypeError("a"));
  > check("cause", caused(1), caused(2));
  > check("same cause", caused(1), caused(1));
  > check("extra field", err, Object.assign(new Error("a"), {code: 1}));
  > check("error/object", err, {});
  > check("exception payload", exn, {...exn});
  > check("symbol", symbol, Symbol("a"));
  > check("symbol/string", symbol, "");
  > check("boolean/object", false, {});
  > check("date/object", new Date(0), {});
  > check("array/object", [], {length: 0});
  > JS
  message false false
  name false false
  cause false false
  same cause true true
  extra field false false
  error/object false false
  exception payload true true
  symbol false false
  symbol/string false false
  boolean/object false false
  date/object false false
  array/object false false

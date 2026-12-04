The arity of a callback that only runs at the end of a recursion must be
determined after the intervening steps.

  $ . ./setup.sh
  $ cat > dune-project <<'EOF'
  > (lang dune 3.13)
  > (using melange 0.1)
  > EOF
  $ cat > dune <<'EOF'
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange.js)
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let rec finish f step n =
  >   if n = 0 then f n 42 else finish f step (step n)
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { finish } = await import(process.argv[2]);
  > function callback(x, y) {
  >   return arguments.length === 1 ? y => x + y : -1;
  > }
  > const result = finish(callback, n => {
  >   if (n === 1) Object.defineProperty(callback, 'length', { value: 1 });
  >   return n - 1;
  > }, 2);
  > console.log(result);
  > assert.equal(result, 42);
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  42
  $ node check.mjs ./_build/default/out/input.mjs
  42

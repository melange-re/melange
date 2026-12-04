Hoisting a call that supplies OCaml unit must keep the explicit undefined
argument observable by a JavaScript callback.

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
  > let repeat f n =
  >   let acc = ref 0 in
  >   for _ = 1 to n do
  >     acc := !acc + f ()
  >   done;
  >   !acc
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { repeat } = await import(process.argv[2]);
  > function unary(value) {
  >   assert.equal(value, undefined);
  >   return arguments.length;
  > }
  > const result = repeat(unary, 2);
  > console.log(result);
  > assert.equal(result, 2);
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  2
  $ node check.mjs ./_build/default/out/input.mjs
  2

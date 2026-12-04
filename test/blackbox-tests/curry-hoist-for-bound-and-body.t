A callback used in a loop bound and in its body runs in the original order.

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
  >  (compile_flags :standard --mel-no-cross-module-opt)
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let down f start stop =
  >   let acc = ref 0 in
  >   for i = f 1 start downto f 2 stop do
  >     acc := 10 * !acc + f 3 i
  >   done;
  >   !acc
  > let result =
  >   let trace = ref 0 in
  >   let staged kind =
  >     trace := !trace * 10 + kind;
  >     fun value -> value
  >   in
  >   let empty = down staged 1 2 in
  >   let before = !trace in
  >   trace := 0;
  >   let taken = down staged 3 1 in
  >   [|empty; before; taken; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [0, 12, 321, 12333]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [0,12,321,12333]
  $ node check.mjs ./_build/default/out/input.mjs
  [0,12,321,12333]

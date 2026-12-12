Successive calls through the same callback can return functions with
different runtime arities.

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
  > let collect f n =
  >   let acc = ref 0 in
  >   for i = 1 to n do
  >     acc := 100 * !acc + f i 2 3
  >   done;
  >   !acc
  > let result =
  >   let trace = ref 0 in
  >   let callback i =
  >     trace := !trace * 10 + i;
  >     match i with
  >     | 2 ->
  >         fun a ->
  >           trace := !trace * 10 + a + 5;
  >           fun b -> 10 * i + a * b
  >     | _ -> fun a b -> 10 * i + a + b
  >   in
  >   let total = collect callback 3 in
  >   [|total; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [152635, 1273]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [152635,1273]
  $ node check.mjs ./_build/default/out/input.mjs
  [152635,1273]

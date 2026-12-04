A callback used in a loop and captured by a returned closure keeps the input
specific to each invocation, even after subsequent calls to the loop.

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
  > let prepare f base n =
  >   let acc = ref base in
  >   for i = 1 to n do
  >     acc := f !acc i
  >   done;
  >   fun x -> f !acc x
  > let result =
  >   let calls = ref 0 in
  >   let staged acc =
  >     incr calls;
  >     fun x -> 10 * acc + x
  >   in
  >   let first = prepare staged 1 2 in
  >   let second = prepare (fun acc x -> acc - x) 40 2 in
  >   let before = !calls in
  >   let a = second 4 in
  >   let b = first 3 in
  >   let c = first 7 in
  >   [|before; a; b; c; !calls|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [2, 33, 1123, 1127, 4]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [2,33,1123,1127,4]
  $ node check.mjs ./_build/default/out/input.mjs
  [2,33,1123,1127,4]

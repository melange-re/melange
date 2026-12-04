The pass hoists an arity-eight adapter. Arity nine still uses generic Curry.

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
  > let result =
  >   let eight f n =
  >     let acc = ref 0 in
  >     for i = 1 to n do acc := !acc + f i 1 2 3 4 5 6 7 done;
  >     !acc
  >   in
  >   let nine f n =
  >     let acc = ref 0 in
  >     for i = 1 to n do acc := !acc + f i 1 2 3 4 5 6 7 8 done;
  >     !acc
  >   in
  >   let stages = ref 0 in
  >   let staged_eight =
  >     eight (fun a -> incr stages; fun _ _ _ _ _ _ h -> a + h) 2
  >   in
  >   let staged_nine =
  >     nine (fun a -> incr stages; fun _ _ _ _ _ _ _ i -> a + i) 2
  >   in
  >   let direct_eight = eight (fun a _ _ _ _ _ _ h -> a - h) 2 in
  >   let direct_nine = nine (fun a _ _ _ _ _ _ _ i -> a - i) 2 in
  >   [|staged_eight; staged_nine; direct_eight; direct_nine; !stages|]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\.(__?[0-9]+|app)\(f[,$)]' _build/default/out/input.js
  Curry.__8(f)
  Curry.app(f,
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [17, 19, -11, -13, 4]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [17,19,-11,-13,4]
  $ node check.mjs ./_build/default/out/input.mjs
  [17,19,-11,-13,4]

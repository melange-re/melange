Calls at the Curry helper limit use the specialised helper. The next arity
uses the generic application path. Both paths preserve staged calls.

  $ . ./setup.sh
  $ cat > dune-project <<'EOF'
  > (lang dune 3.13)
  > (using melange 0.1)
  > EOF
  $ cat > dune <<'EOF'
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (compile_flags :standard --mel-no-cross-module-opt)
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let eight f n =
  >   let acc = ref 0 in
  >   for i = 1 to n do acc := !acc + f i 1 2 3 4 5 6 7 done;
  >   !acc
  > let nine f n =
  >   let acc = ref 0 in
  >   for i = 1 to n do acc := !acc + f i 1 2 3 4 5 6 7 8 done;
  >   !acc
  > let result =
  >   let stages = ref 0 in
  >   let f a =
  >     incr stages;
  >     fun b c d e f g h -> a + b + c + d + e + f + g + h
  >   in
  >   let total_eight = eight f 2 in
  >   let total_nine =
  >     nine (fun a -> incr stages; fun b c d e f g h i -> a + b + c + d + e + f + g + h + i) 2
  >   in
  >   [|total_eight; total_nine; !stages|]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\.(_[0-9]+|app)\(f' _build/default/out/input.js
  Curry._8(f
  Curry.app(f
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [59, 75, 4]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [59,75,4]
  $ node check.mjs ./_build/default/out/input.mjs
  [59,75,4]

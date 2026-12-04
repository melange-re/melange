Replacing a callback in a mutable slot must affect the next iteration.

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
  > let run next slot n =
  >   let acc = ref 0 in
  >   for i = 1 to n do
  >     let value = (!slot) !acc i in
  >     acc := next value i
  >   done;
  >   !acc
  > let result =
  >   let stages = ref 0 in
  >   let slot = ref (fun acc i -> acc + i) in
  >   let next value i =
  >     if i = 1 then
  >       slot :=
  >         (fun acc ->
  >           incr stages;
  >           fun x -> 10 * acc + x);
  >     2 * value
  >   in
  >   let total = run next slot 3 in
  >   [|total; !stages|]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\._2\(slot\.contents,' _build/default/out/input.js
  Curry._2(slot.contents,
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [886, 2]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [886,2]
  $ node check.mjs ./_build/default/out/input.mjs
  [886,2]

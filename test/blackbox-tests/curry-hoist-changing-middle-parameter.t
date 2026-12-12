A recursive function keeps the two invariant callbacks in their argument
positions when the callback between them changes.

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
  > let rec walk left change right n acc =
  >   if n = 0 then acc
  >   else
  >     let value = right (change (left acc n)) n in
  >     walk left (fun x -> change x + n) right (n - 1) value
  > let result =
  >   let trace = ref 0 in
  >   let left acc =
  >     trace := !trace * 10 + 1;
  >     fun n -> acc + n
  >   in
  >   let change x =
  >     trace := !trace * 10 + 2;
  >     x - 1
  >   in
  >   let right value n =
  >     trace := !trace * 10 + 3;
  >     2 * value + n
  >   in
  >   let value = walk left change right 3 0 in
  >   [|value; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [59, 123123123]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [59,123123123]
  $ node check.mjs ./_build/default/out/input.mjs
  [59,123123123]

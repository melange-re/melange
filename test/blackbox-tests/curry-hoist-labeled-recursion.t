Recursive calls preserve the argument positions of labeled callbacks.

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
  > let rec walk ~project ~acc ~combine = function
  >   | [] -> acc
  >   | x :: rest ->
  >       let value = project x in
  >       let acc = combine acc value in
  >       walk ~combine ~acc ~project rest
  > let result =
  >   let trace = ref 0 in
  >   let project x =
  >     trace := !trace * 10 + x;
  >     2 * x
  >   in
  >   let combine acc =
  >     trace := !trace * 10 + 9;
  >     fun value -> 10 * acc + value
  >   in
  >   let total = walk ~combine ~project ~acc:1 [2; 3] in
  >   [|total; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [146, 2939]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [146,2939]
  $ node check.mjs ./_build/default/out/input.mjs
  [146,2939]

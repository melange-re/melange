A callback used in a while-loop condition must run before the body, even
on the final check.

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
  > let repeat keep_going tick limit =
  >   let i = ref 0 in
  >   while keep_going !i limit do
  >     tick !i;
  >     incr i
  >   done;
  >   !i
  > let result =
  >   let trace = ref 0 in
  >   let keep_going i =
  >     trace := !trace * 10 + i + 1;
  >     fun limit -> i < limit
  >   in
  >   let tick i = trace := !trace * 10 + i + 5 in
  >   let empty = repeat keep_going tick 0 in
  >   let first_trace = !trace in
  >   trace := 0;
  >   let visited = repeat keep_going tick 2 in
  >   [|empty; first_trace; visited; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [0, 1, 2, 15263]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [0,1,2,15263]
  $ node check.mjs ./_build/default/out/input.mjs
  [0,1,2,15263]

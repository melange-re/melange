Mutually recursive functions share the same callback without changing its
staged evaluation.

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
  > let alternate f n =
  >   let rec even i acc =
  >     if i = 0 then acc else odd (i - 1) (f acc i)
  >   and odd i acc =
  >     if i = 0 then acc else even (i - 1) (f i acc)
  >   in
  >   even n 0
  > let result =
  >   let visits = ref 0 in
  >   let staged x =
  >     incr visits;
  >     fun y -> 10 * x + y
  >   in
  >   let first = alternate staged 4 in
  >   let second = alternate (fun x y -> 10 * x - y) 4 in
  >   let empty = alternate staged 0 in
  >   [|first; second; empty; !visits|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [352, -328, 0, 4]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [352,-328,0,4]
  $ node check.mjs ./_build/default/out/input.mjs
  [352,-328,0,4]

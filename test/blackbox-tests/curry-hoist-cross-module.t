Callbacks passed across a module boundary keep their call semantics with or
without cross-module optimisation.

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
  >  (compile_flags :standard %{env:CALLBACK_COMPILE_FLAGS=--mel-cross-module-opt})
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > fold.mli <<'EOF'
  > val run : (int -> int -> int) -> int list -> int
  > EOF
  $ cat > fold.ml <<'EOF'
  > let run f xs =
  >   let rec loop acc = function
  >     | [] -> acc
  >     | x :: rest -> loop (f acc x) rest
  >   in
  >   loop 0 xs
  > EOF
  $ cat > input.ml <<'EOF'
  > let result =
  >   let stages = ref 0 in
  >   let callback acc =
  >     incr stages;
  >     fun x -> 10 * acc + x
  >   in
  >   let empty = Fold.run callback [] in
  >   let total = Fold.run callback [1; 2; 3] in
  >   [|empty; total; !stages|]
  > EOF
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [0, 123, 3]);
  > console.log(JSON.stringify(result));
  > EOF
  $ dune build @melange
  $ node check.mjs ./_build/default/out/input.js
  [0,123,3]
  $ node check.mjs ./_build/default/out/input.mjs
  [0,123,3]
  $ CALLBACK_COMPILE_FLAGS=--mel-no-cross-module-opt dune build @melange
  $ node check.mjs ./_build/default/out/input.js
  [0,123,3]
  $ node check.mjs ./_build/default/out/input.mjs
  [0,123,3]

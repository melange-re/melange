A predicate in a pattern guard must run once before fallthrough.
Only the selected branch calls the accumulator callback.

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
  > type item = Candidate of int | Forced of int
  > let rec walk accept add acc = function
  >   | [] -> acc
  >   | Candidate n :: rest when accept acc n ->
  >       walk accept add (add acc n) rest
  >   | Candidate _ :: rest -> walk accept add acc rest
  >   | Forced n :: rest -> walk accept add (add acc n) rest
  > let result =
  >   let trace = ref 0 in
  >   let accept acc =
  >     trace := !trace * 10 + 1;
  >     fun n -> n >= acc
  >   in
  >   let add acc n =
  >     trace := !trace * 10 + 2;
  >     acc + n
  >   in
  >   let total = walk accept add 0 [Candidate 2; Candidate 1; Forced 3; Candidate 5] in
  >   [|total; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [10, 121212]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [10,121212]
  $ node check.mjs ./_build/default/out/input.mjs
  [10,121212]

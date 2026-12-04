Curried and uncurried callbacks keep their calling conventions in the same loop.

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
  >  (preprocess (pps melange.ppx))
  >  (compile_flags :standard --mel-no-cross-module-opt)
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let fold (direct : (int -> int -> int [@u])) curried n =
  >   let acc = ref 2 in
  >   for i = 1 to n do
  >     let next = (direct i !acc [@u]) in
  >     acc := curried next i
  >   done;
  >   !acc
  > let result =
  >   let calls = ref 0 in
  >   let callback acc =
  >     incr calls;
  >     fun i -> acc + 2 * i
  >   in
  >   let total = fold (fun [@u] i acc -> 10 * i + acc) callback 3 in
  >   [|total; !calls|]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\._[0-9]+\([a-z]+,|direct\(i, acc\)' _build/default/out/input.js
  direct(i, acc)
  Curry._2(curried,
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [74, 3]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [74,3]
  $ node check.mjs ./_build/default/out/input.mjs
  [74,3]

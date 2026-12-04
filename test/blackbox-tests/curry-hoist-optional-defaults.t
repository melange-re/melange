Calling callbacks must preserve when default arguments are evaluated.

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
  > let fold f g n =
  >   let acc = ref 0 in
  >   for i = 1 to n do
  >     let first = f !acc i in
  >     acc := g first i
  >   done;
  >   !acc
  > let result =
  >   let defaults = ref 0 in
  >   let step ?(bias = (incr defaults; !defaults * 10)) acc i =
  >     acc + i + bias
  >   in
  >   let omitted acc i = step acc i in
  >   let supplied acc i = step ~bias:100 acc i in
  >   let empty = fold omitted supplied 0 in
  >   let before = !defaults in
  >   let total = fold omitted supplied 3 in
  >   [|empty; before; total; !defaults|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [0, 0, 372, 3]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [0,0,372,3]
  $ node check.mjs ./_build/default/out/input.mjs
  [0,0,372,3]

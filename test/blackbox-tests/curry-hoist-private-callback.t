Fresh callbacks supplied at known local call sites can still be normalised
when their runtime arities differ. The worker keeps the changing parameter
between the two callbacks.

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
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let result =
  >   let stage_count = ref 0 in
  >   let rec fold f delta g acc = function
  >     | [] -> acc
  >     | x :: rest -> fold f (delta + 1) g (g (delta + f acc x) x) rest
  >   in
  >   let direct =
  >     fold (fun acc x -> acc + x) 5
  >       (fun acc ->
  >         incr stage_count;
  >         fun x -> 10 * acc + x)
  >       0 [1; 2]
  >   in
  >   let staged =
  >     fold
  >       (fun acc ->
  >         incr stage_count;
  >         fun x -> 10 * acc + x)
  >       5 (fun acc x -> acc + x) 0 [1; 2]
  >   in
  >   [|direct; staged; !stage_count|]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\.__2\([fg]\)' _build/default/out/input.js
  Curry.__2(f)
  Curry.__2(g)
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [692, 80, 4]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [692,80,4]
  $ node check.mjs ./_build/default/out/input.mjs
  [692,80,4]

Calling a JavaScript callback must not read its length before the first
iteration or keep using an arity that changed during an earlier call.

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
  > let sum f n =
  >   let acc = ref 0 in
  >   for i = 1 to n do
  >     acc := !acc + f i 10
  >   done;
  >   !acc
  > let run f n =
  >   let rec sum_local callback acc i =
  >     if i > n then acc
  >     else sum_local callback (acc + callback i 10) (i + 1)
  >   in
  >   let observed = sum_local f 0 1 in
  >   let direct = sum_local (fun x y -> x + y) 0 1 in
  >   [|observed; direct|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { run, sum } = await import(process.argv[2]);
  > let reads = 0;
  > const observed = Object.defineProperty((a, b) => a + b, 'length', {
  >   get() {
  >     reads++;
  >     return 2;
  >   },
  > });
  > const empty = sum(observed, 0);
  > function makeChanging() {
  >   return function changing(a, b) {
  >     Object.defineProperty(changing, 'length', { value: 1 });
  >     return arguments.length === 1 ? x => a + x + 100 : a + b;
  >   };
  > }
  > const result = [empty, reads, sum(makeChanging(), 2), run(makeChanging(), 2)];
  > console.log(JSON.stringify(result));
  > assert.deepEqual(result, [0, 0, 123, [123, 23]]);
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [0,0,123,[123,23]]
  $ node check.mjs ./_build/default/out/input.mjs
  [0,0,123,[123,23]]

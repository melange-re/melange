Completing an application of a nine-argument callback must preserve when
each stage executes.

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
  > let run f note n =
  >   let acc = ref 0 in
  >   for i = 1 to n do
  >     let pending = f i 2 3 in
  >     let () = note i in
  >     acc := !acc + pending 4 5 6 7 8 9
  >   done;
  >   !acc
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { run } = await import(process.argv[2]);
  > const trace = [];
  > function staged(a) {
  >   trace.push(`first${a}`);
  >   return (b, c) => {
  >     trace.push(`middle${a}`);
  >     return (d, e, f, g, h, i) => {
  >       trace.push(`last${a}`);
  >       return a + b + c + d + e + f + g + h + i;
  >     };
  >   };
  > }
  > function wide(a, b, c, d, e, f, g, h, i) {
  >   trace.push(`wide${a}`);
  >   return a + b + c + d + e + f + g + h + i;
  > }
  > function note(i) {
  >   trace.push(`note${i}`);
  > }
  > const result = [run(staged, note, 2), run(wide, note, 2), trace];
  > assert.deepEqual(result, [91, 91, [
  >   'first1', 'middle1', 'note1', 'last1',
  >   'first2', 'middle2', 'note2', 'last2',
  >   'note1', 'wide1', 'note2', 'wide2',
  > ]]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [91,91,["first1","middle1","note1","last1","first2","middle2","note2","last2","note1","wide1","note2","wide2"]]
  $ node check.mjs ./_build/default/out/input.mjs
  [91,91,["first1","middle1","note1","last1","first2","middle2","note2","last2","note1","wide1","note2","wide2"]]

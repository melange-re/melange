A callback's length getter must run after its arguments and inside the
exception handler that surrounds the call.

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
  > let run f argument count =
  >   let acc = ref 0 in
  >   for i = 1 to count do
  >     try acc := !acc + f i (argument i)
  >     with _ -> acc := !acc + 100
  >   done;
  >   !acc
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { run } = await import(process.argv[2]);
  > const trace = [];
  > const callback = Object.defineProperty((x, y) => x + y, 'length', {
  >   get() {
  >     trace.push('length');
  >     if (trace.length < 3) throw new Error('length getter');
  >     return 2;
  >   },
  > });
  > let outcome;
  > try {
  >   outcome = run(callback, i => {
  >     trace.push(`arg${i}`);
  >     return 10 * i;
  >   }, 2);
  > } catch (error) {
  >   outcome = error.message;
  > }
  > const result = [outcome, trace];
  > console.log(JSON.stringify(result));
  > assert.deepEqual(result, [122, ['arg1', 'length', 'arg2', 'length']]);
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [122,["arg1","length","arg2","length"]]
  $ node check.mjs ./_build/default/out/input.mjs
  [122,["arg1","length","arg2","length"]]

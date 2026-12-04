The recursion stays in constant stack space, including for a staged callback.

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
  > let rec repeat f n acc =
  >   if n = 0 then acc
  >   else repeat f (n - 1) (f acc (n land 1))
  > let result =
  >   let calls = ref 0 in
  >   let staged acc =
  >     incr calls;
  >     fun digit -> acc + digit
  >   in
  >   let total = repeat staged 50_001 0 in
  >   [|total; !calls|]
  > EOF
  $ dune build @melange
  $ grep -o 'while (true)' _build/default/out/input.js
  while (true)
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [25001, 50001]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [25001,50001]
  $ node check.mjs ./_build/default/out/input.mjs
  [25001,50001]

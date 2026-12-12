All supplied arguments are evaluated before the first stage of a callback.
A raising argument prevents that stage from running.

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
  > let run f argument count =
  >   let acc = ref 0 in
  >   for i = 1 to count do
  >     acc := f !acc (argument i)
  >   done;
  >   !acc
  > let result =
  >   let exception Stop in
  >   let trace = ref 0 in
  >   let callback acc =
  >     trace := !trace * 10 + 3;
  >     fun x ->
  >       trace := !trace * 10 + 4;
  >       acc + x
  >   in
  >   let result =
  >     try
  >       run callback
  >         (fun i ->
  >           trace := !trace * 10 + i;
  >           if i = 2 then raise Stop else i)
  >         3
  >     with Stop -> 42
  >   in
  >   [|result; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [42, 1342]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [42,1342]
  $ node check.mjs ./_build/default/out/input.mjs
  [42,1342]

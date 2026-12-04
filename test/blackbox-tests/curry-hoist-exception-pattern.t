An exception from the second stage of a callback selects the exception
branch of the match. The recursive call must continue with its result.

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
  > exception Reject of int
  > let rec walk f recover acc = function
  >   | [] -> acc
  >   | x :: rest ->
  >       match f acc x with
  >       | value -> walk f recover value rest
  >       | exception Reject delta -> walk f recover (recover acc delta) rest
  > let result =
  >   let trace = ref 0 in
  >   let f acc =
  >     trace := !trace * 10 + 1;
  >     fun x ->
  >       trace := !trace * 10 + x;
  >       if x = 3 then raise (Reject (acc + x));
  >       10 * acc + x
  >   in
  >   let recover acc delta =
  >     trace := !trace * 10;
  >     acc + delta
  >   in
  >   let value = walk f recover 1 [2; 3; 5] in
  >   [|value; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [275, 1213015]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [275,1213015]
  $ node check.mjs ./_build/default/out/input.mjs
  [275,1213015]

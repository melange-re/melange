Re-entering the same recursive function with a different callback must not
replace the callback used by the outer invocation.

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
  > let rec fold f acc = function
  >   | [] -> acc
  >   | x :: rest -> fold f (f acc x) rest
  > let result =
  >   let trace = ref 0 in
  >   let outer acc =
  >     trace := !trace * 10 + 1;
  >     fun x ->
  >       trace := !trace * 10 + x;
  >       match x with
  >       | 2 ->
  >           fold
  >             (fun acc x ->
  >               trace := !trace * 10 + x;
  >               acc - x)
  >             acc [4; 5]
  >       | _ -> 10 * acc + x
  >   in
  >   let value = fold outer 3 [2; 7] in
  >   [|value; !trace|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [-53, 124517]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [-53,124517]
  $ node check.mjs ./_build/default/out/input.mjs
  [-53,124517]

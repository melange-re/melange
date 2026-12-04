Recursive calls must keep invariant callbacks in their original positions.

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
  > let rec walk combine step n acc =
  >   if n = 0 then acc
  >   else
  >     let next = step n acc in
  >     walk combine (fun x y -> 1 + step x y) (n - 1) (combine acc next)
  > let result =
  >   let calls = ref [] in
  >   let combine x =
  >     calls := x :: !calls;
  >     fun y -> x + y
  >   in
  >   let total = walk combine (fun n acc -> n + acc) 3 0 in
  >   [|total; List.length !calls; List.fold_left (fun n x -> 10 * n + x) 0 (List.rev !calls)|]
  > EOF
  $ dune build @melange
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [21, 3, 39]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [21,3,39]
  $ node check.mjs ./_build/default/out/input.mjs
  [21,3,39]

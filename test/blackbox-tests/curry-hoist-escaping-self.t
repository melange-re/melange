A recursive function whose own value escapes keeps its original calling
convention, even if it calls its callback in a loop.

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
  > let rec sum f n =
  >   let acc = ref 0 in
  >   for i = 1 to n do acc := !acc + f i n done;
  >   if n = 0 then !acc
  >   else !acc + (Sys.opaque_identity sum) f (n - 1)
  > let result = sum (fun i n -> 10 * n + i) 3
  > EOF
  $ dune build @melange
  $ grep -o 'Curry\.__2(f)' _build/default/out/input.js
  [1]
  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.equal(result, 150);
  > console.log(result);
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  150
  $ node check.mjs ./_build/default/out/input.mjs
  150

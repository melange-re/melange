Fold boolean comparisons with known results. Comparing the result of
Stdlib.compare with zero should still produce a direct comparison.

  $ . ./setup.sh
  $ cat > dune-project << EOF
  > (lang dune 3.13)
  > (using melange 0.1)
  > EOF

  $ cat > dune << EOF
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange))
  > EOF

  $ cat > comparisons.ml << EOF
  > let equal () = true = false
  > let order () = compare false true
  > let bounded x = x <= true
  > let impossible x = true < x
  > let before (x : bool) y = compare x y < 0
  > let same (x : bool) y = compare x y = 0
  > EOF

Folding the result must preserve the effects of evaluating the operands.

  $ cat > run.ml << EOF
  > let bounded f = f () <= true
  > let () =
  >   let calls = ref 0 in
  >   assert (bounded (fun () -> incr calls; false));
  >   assert (!calls = 1)
  > EOF

  $ dune build @melange
  $ grep -E 'require|return' _build/default/out/comparisons.js
    return false;
    return -1;
    return true;
    return false;
    return x < y;
    return x === y;
  $ node _build/default/out/run.js

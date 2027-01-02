Bool.logand, Bool.logor and Bool.logxor return JavaScript booleans.

  $ . ./setup.sh
  $ cat > dune-project << EOF
  > (lang dune 3.13)
  > (using melange 0.1)
  > EOF

  $ cat > dune << EOF
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange)
  >  (compile_flags :standard --mel-cross-module-opt))
  > EOF

  $ cat > test.ml << EOF
  > let check x y =
  >   assert (Bool.logand x y = (x && y));
  >   assert (Bool.logor x y = (x || y));
  >   assert (Bool.logxor x y = (x <> y))
  > let () =
  >   check false false;
  >   check false true;
  >   check true false;
  >   check true true
  > EOF

Both arguments must be evaluated even when the first determines the result.

  $ cat >> test.ml << EOF
  > let () =
  >   let calls = ref 0 in
  >   let tick () = incr calls; true in
  >   assert (not (Bool.logand false (tick ())));
  >   assert (Bool.logor true (tick ()));
  >   assert (!calls = 2)
  > EOF

  $ dune build @melange
  $ node _build/default/out/test.js

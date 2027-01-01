Each argument should read the getter exactly once, even when the result
of the boolean operation is known. A second read returns the opposite value.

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
  >  (compile_flags :standard --mel-cross-module-opt)
  >  (preprocess (pps melange.ppx)))
  > EOF

  $ cat > operations.ml <<'EOF'
  > type t
  > external get : t -> bool = "flag" [@@mel.get]
  > let both o = Bool.logand false (get o)
  > let either (o : < flag : bool > Js.t) = Bool.logor true o##flag
  > let smaller o = min false (get o)
  > let larger o = max true (get o)
  > EOF
  $ dune build @melange
  $ node <<'EOF'
  > const ops = require('./_build/default/out/operations.js');
  > function check(name, first) {
  >   let reads = 0;
  >   const result = ops[name]({ get flag() { return ++reads === 1 ? first : !first; } });
  >   console.log(name, result, reads);
  > }
  > check("both", false);
  > check("either", true);
  > check("smaller", false);
  > check("larger", true);
  > EOF
  both false 1
  either true 1
  smaller false 1
  larger true 1

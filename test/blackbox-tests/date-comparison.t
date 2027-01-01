Date equality follows millisecond equality. Comparison orders invalid dates first.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ cat > run.ml <<'ML'
  > let check a b = a = b, compare a b, compare b a
  > ML
  $ dune build @melange
  $ node <<'JS'
  > const {check} = require('./_build/default/out/run.js');
  > const epoch = new Date(0), bad = new Date(NaN);
  > console.log(check(bad, epoch));
  > console.log(check(bad, new Date(NaN)), check(bad, bad));
  > console.log(check(epoch, new Date(0)), check(epoch, new Date(2592000000)));
  > console.log(check({d: bad}, {d: epoch}), check([bad], [epoch]));
  > console.log(check(epoch, Object.assign(new Date(0), {length: 1})));
  > JS
  [ true, NaN, NaN ]
  [ true, NaN, NaN ] [ true, 0, 0 ]
  [ true, 0, 0 ] [ false, -2592000000, 2592000000 ]
  [ true, 0, 0 ] [ true, NaN, NaN ]
  [ true, -1, 1 ]

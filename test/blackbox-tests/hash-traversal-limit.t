The getter breaks the cycle after five reads so a missing bound cannot hang the test.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange))' > dune
  $ echo 'let hash x = Hashtbl.hash_param 10 5 x' > run.ml
  $ dune build @melange
  $ node <<'JS'
  > const {hash} = require('./_build/default/out/run.js');
  > let reads = 0;
  > hash({value: undefined, get next() { return ++reads <= 5 ? this : null; }});
  > console.log(reads);
  > JS
  6

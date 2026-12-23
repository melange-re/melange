Only consecutive, zero-based field names produce arrays, including when a
placeholder is needed for a cycle.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ cat > run.ml <<'ML'
  > type t = { next : t [@mel.as "0"]; value : int [@mel.as "1"] }
  > let rec a = { next = a; value = 1 }
  > let rec b = { next = c; value = 2 } and c = { next = b; value = 3 }
  > let make value = let rec n = { next = n; value } in n
  > let init value = let rec n = Js.log "init"; { next = n; value } in n
  > let copy = { a with value = 4 }
  > type sparse = { self : sparse [@mel.as "0"]; value : int [@mel.as "2"] }
  > let rec sparse = { self = sparse; value = 5 }
  > ML
  $ dune build @melange
  $ node <<'JS'
  > const {a, b, c, make, init, copy, sparse} = require('./_build/default/out/run.js');
  > for (const n of [a, b, c, make(6), sparse])
  >   console.log(Array.isArray(n), n[0][0] === n, n[1] ?? n[2]);
  > console.log("copy", Array.isArray(copy), copy[0] === a, copy[1]);
  > try { const n = init(7); console.log(Array.isArray(n), n[0] === n, n[1]); }
  > catch (e) { console.log(e.name); }
  > JS
  false true 1
  false true 2
  false true 3
  false true 6
  false true 5
  copy true true 4
  init
  ReferenceError

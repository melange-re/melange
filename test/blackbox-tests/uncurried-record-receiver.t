Belt.HashMap and Belt.HashSet pass the hash function to a helper on insertion
and call the record field directly on lookup. Both calls should be unbound.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > type t = { hash : (int -> int [@u]) }
  > let direct h key = h.hash key [@u]
  > let[@inline never] apply (hash : (int -> int [@u])) key = hash key [@u]
  > let indirect h key = apply h.hash key
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function direct(/,/^}/p' run.js
  function direct(h, key) {
    return (0, h.hash)(key);
  }
  $ node <<'JS'
  > 'use strict';
  > const m = require("./run.js");
  > const h = { hash(x) { return this === undefined ? x : x + 1; } };
  > console.log(m.direct(h, 7), m.indirect(h, 7));
  > JS
  7 7

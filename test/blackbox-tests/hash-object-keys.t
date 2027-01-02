  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange))' > dune
  $ cat > run.ml <<'ML'
  > let hash x = Hashtbl.hash_param 32 64 x
  > let limited x = Hashtbl.hash_param 10 3 x
  > let check name x y =
  >   let t = Hashtbl.create 1 in
  >   Hashtbl.add t x 7;
  >   Js.log4 name (x = y) (hash x = hash y) (Hashtbl.find_opt t y)
  > ML
  $ dune build @melange
  $ node <<'JS'
  > const {check, hash, limited} = require('./_build/default/out/run.js');
  > check('fields', {a: 1, b: 2}, {b: 2, a: 1});
  > check('nested', [{a: 1, b: null}], [{b: null, a: 1}]);
  > check('array', Object.assign([], {extra: 1}), []);
  > check('date', Object.assign(new Date(0), {extra: 1}), new Date(0));
  > console.log('length', hash(Object.assign(new Date(0), {length: 1})) === hash(new Date(0)));
  > const fields = Array.from({length: 100}, (_, i) => ['k' + i, i]);
  > check('wide', Object.fromEntries(fields), Object.fromEntries(fields.reverse()));
  > let reads = '';
  > hash({get b() { reads += 'b'; return 2; }, get a() { reads += 'a'; return 1; }});
  > console.log('getters', reads);
  > // b still precedes c, but a must displace c when only two fields fit.
  > const first = {c: 3, b: 2, d: 4};
  > limited(first);
  > const key = {c: 3, get b() { limited(first); return 2; }, a: 1};
  > const sorted = {a: 1, b: 2, c: 3};
  > console.log('limited', limited(key) === limited(sorted), limited([key]) === limited([sorted]));
  > JS
  fields true true 7
  nested true true 7
  array true true 7
  date true true 7
  length true
  wide true true 7
  getters ba
  limited true true

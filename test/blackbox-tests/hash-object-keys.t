  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange))' > dune
  $ cat > run.ml <<'ML'
  > let hash x = Hashtbl.hash_param 32 64 x
  > let check name x y =
  >   let t = Hashtbl.create 1 in
  >   Hashtbl.add t x 7;
  >   Js.log4 name (x = y) (hash x = hash y) (Hashtbl.find_opt t y)
  > ML
  $ dune build @melange
  $ node <<'JS'
  > const {check, hash} = require('./_build/default/out/run.js');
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
  > JS
  fields true false undefined
  nested true false undefined
  array true false undefined
  date true false undefined
  length false
  wide true false undefined
  getters ba

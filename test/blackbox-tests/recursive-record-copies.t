At 20 fields, record updates use a copy followed by assignments. Check
cycles, untouched fields and how many times the source was evaluated.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ cat > run.ml <<'ML'
  > type t = {
  >   next : t; link : t option option; value : int;
  >   a : int; b : int; c : int; d : int; e : int; f : int; g : int; h : int;
  >   i : int; j : int; k : int; l : int; m : int; n : int; o : int; p : int; q : int
  > }
  > let rec base = {
  >   next = base; link = None; value = 0;
  >   a=1; b=2; c=3; d=4; e=5; f=6; g=7; h=8;
  >   i=9; j=10; k=11; l=12; m=13; n=14; o=15; p=16; q=17
  > }
  > let source () = Js.log "copy"; base
  > let local () =
  >   let rec n = let copy = { (source ()) with next = n; value = 1 } in copy in n
  > let mutual () =
  >   let rec a = { (source ()) with next = b; value = 2 }
  >   and b = { base with next = a; value = 3 } in a
  > let nested () =
  >   let rec a = Some (Some { (source ()) with link = b; value = 4 })
  >   and b =
  >     let copy = { (source ()) with link = a; value = 5 } in
  >     let wrapped = Some (Some copy) in wrapped
  >   in a
  > ML
  $ cat > top.ml <<'ML'
  > open Run
  > let rec n =
  >   let rec get i = if i = 0 then source () else get (i - 1) in
  >   { (get 1) with next = n; value = 6 }
  > ML

Only field "0" changes. An untouched field determines the copy's layout.

  $ fields= values=
  $ for i in $(seq 1 19); do
  >   fields="$fields f$i : int [@mel.as \"$i\"];"
  >   values="$values f$i = $i;"
  > done
  $ cat > dense.ml <<ML
  > type t = { next : t [@mel.as "0"]; $fields }
  > let rec base = { next = base; $values }
  > let self x = let rec a = { x with next = a } in a
  > let mutual x = let rec a = { x with next = b } and b = { x with next = a } in a
  > ML
  $ sed 's/"19"/"last"/' dense.ml > mixed.ml
  $ dune build @melange
  $ cd _build/default/out
  $ node <<'JS'
  > const {local, mutual, nested} = require('./run.js');
  > function check(make, key = 'next') {
  >   const n = make();
  >   console.log(make.name, n[key][key] === n, n.value, n[key].value, n.q);
  > }
  > check(local);
  > check(mutual);
  > check(nested, 'link');
  > check(function top() { return require('./top.js').n; });
  > for (const [file, last] of [['dense', 19], ['mixed', 'last']]) {
  >   const {base, self, mutual} = require('./' + file + '.js');
  >   for (const copy of [self, mutual]) {
  >     const a = copy(base), b = a[0];
  >     const layout = Array.isArray(b) ? 'array' : 'object';
  >     console.log(file, a === b ? 'self' : 'mutual', layout, a !== base && b[0] === a, b[last]);
  >   }
  > }
  > JS
  copy
  local true 1 1 17
  copy
  mutual true 2 3 17
  copy
  copy
  nested true 4 5 17
  copy
  top true 6 6 17
  dense self array true 19
  dense mutual array true 19
  mixed self object true 19
  mixed mutual object true 19

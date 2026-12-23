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
  $ dune build @melange
  $ cd _build/default/out
  $ node <<'JS'
  > const {local, mutual, nested} = require('./run.js');
  > function check(make, key = 'next') {
  >   try {
  >     const n = make();
  >     console.log(make.name, n[key][key] === n, n.value, n[key].value, n.q);
  >   } catch (e) { console.log(make.name, e.name); }
  > }
  > check(local);
  > check(mutual);
  > check(nested, 'link');
  > check(function top() { return require('./top.js').n; });
  > JS
  copy
  local ReferenceError
  copy
  mutual ReferenceError
  copy
  nested ReferenceError
  copy
  top ReferenceError

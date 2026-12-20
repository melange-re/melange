At 20 fields, a record update copies the source and writes the changed fields.
An unused update of a fresh record should keep only the calls to log.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.8)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (libraries melange.js) (target out))' > dune
  $ cat > input.ml <<'ML'
  > type t = {
  >   a:int; b:int; c:int; d:int; e:int; f:int; g:int; h:int; i:int; j:int;
  >   k:int; l:int; m:int; n:int; o:int; p:int; q:int; r:int; s:int; t:int
  > }
  > let[@inline always] make a =
  >   { a; b=0; c=0; d=0; e=0; f=0; g=0; h=0; i=0; j=0;
  >     k=0; l=0; m=0; n=0; o=0; p=0; q=0; r=0; s=0; t=0 }
  > let unused log = let _ = { (make (log 0)) with a = log 1; b = log 2 } in ()
  > let used x = { (make x) with b = 42 }
  > let unknown r = let _ = { r with b = 42 } in ()
  > let reads r = let _ = { (make r.a) with b = r.b } in ()
  > ML
  $ dune build @melange
  $ node <<'JS'
  > const { make, unused, used, unknown, reads } = require('./_build/default/out/input.js')
  > console.log(unused.toString())
  > unused(i => { console.log(i); return i })
  > console.log(used(1).b)
  > const r = {
  >   ...make(0),
  >   get a() { console.log('a'); return 0 },
  >   get b() { console.log('b'); return 0 }
  > }
  > unknown(r)
  > reads(r)
  > JS
  function unused(log) {
    const newrecord = Caml_obj.caml_obj_dup({
      a: Curry._1(log, 0),
      b: 0,
      c: 0,
      d: 0,
      e: 0,
      f: 0,
      g: 0,
      h: 0,
      i: 0,
      j: 0,
      k: 0,
      l: 0,
      m: 0,
      n: 0,
      o: 0,
      p: 0,
      q: 0,
      r: 0,
      s: 0,
      t: 0
    });
    newrecord.b = Curry._1(log, 2);
    newrecord.a = Curry._1(log, 1);
  }
  0
  2
  1
  42
  a
  b
  a
  b

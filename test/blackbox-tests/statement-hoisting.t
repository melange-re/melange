Either evaluation order gives 1 and 2. Interleaving the operands gives 2 twice.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > type pair = { x : int; y : int }
  > external make : x:int -> y:int -> _ = "" [@@mel.obj]
  > let test next f obj =
  >   let r = ref 0 in
  >   let[@inline always] read n = r := n; let k = next () in k + k + !r in
  >   Js.log (read 1, read 2);
  >   Js.log [|read 1; read 2|];
  >   Js.log {x = read 1; y = read 2};
  >   Js.log (make ~x:(read 1) ~y:(read 2));
  >   Js.log (f (read 1) (read 2));
  >   Js.log ((if read 1 = 1 then abs else (~-)) (read 2));
  >   Js.log (read 1, (try read 2 with Exit -> 0));
  >   Js.log (read 1, (match next () with 0 -> read 2 | 1 -> read 3 | _ -> read 4));
  >   Js.log (obj##add (read 1) (read 2));
  >   for i = read 1 to read 2 do Js.log i done
  > EOF
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (target out) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ dune build @melange
  $ node <<'EOF'
  > const {test} = require('./_build/default/out/input.js');
  > test(() => 0, (a, b) => [a, b], {n: 10, add(a, b) { return this.n + a + b; }});
  > EOF
  [ 1, 2 ]
  [ 1, 2 ]
  { x: 1, y: 2 }
  { x: 1, y: 2 }
  [ 1, 2 ]
  2
  [ 1, 2 ]
  [ 1, 2 ]
  13
  1
  2

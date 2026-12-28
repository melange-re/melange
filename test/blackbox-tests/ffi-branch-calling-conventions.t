Only the direct call should bind `this` to box. Both calls pass one argument.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js) (preprocess (pps melange.ppx)))' > dune
  $ cat > run.ml <<'ML'
  > [%%raw {|globalThis.box = { count() { return [this === box, arguments.length] } }|}]
  > type fn = unit -> bool * int
  > external direct : 'a -> bool * int = "count" [@@mel.scope "box"]
  > external alias : fn = "count" [@@mel.scope "box"]
  > let pick c =
  >   let choose x = if c then direct x else alias x in
  >   choose ()
  > let () = Js.log2 (pick true) (pick false)
  > ML
  $ dune build @melange
  $ node _build/default/out/run.js
  [ true, 1 ] [ false, 1 ]

Expanding a variant or checking an optional field must only evaluate it once.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > let box : 'a -> < value : 'a > Js.t =
  >   [%mel.raw {|x => ({get value() { process.stdout.write("get "); return x }})|}]
  > external event : ([ `click of int ] [@mel.string]) -> unit = "log" [@@mel.scope "console"]
  > external log : ?x:'a -> unit -> unit = "log" [@@mel.scope "console"]
  > external obj : ?x:'a -> unit -> _ = "" [@@mel.obj]
  > let () =
  >   let x = box (Some None) in
  >   event (box (`click 1))##value;
  >   event (`click ((box 2)##value));
  >   log ?x:x##value ();
  >   Js.log (obj ?x:x##value ())
  > EOF
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (target out) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ dune build @melange
  $ node _build/default/out/input.js
  get get click 1
  get get click 2
  get get undefined
  get get { x: undefined }

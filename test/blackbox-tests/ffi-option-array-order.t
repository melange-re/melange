Inlining a callback must preserve which external sees the finished array.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.20)' '(using melange 1.0)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js) (preprocess (pps melange.ppx)))' > dune
  $ cat > plain.ml <<'ML'
  > external install : unit -> int = "install"
  > external consume : 'a option array -> int = "consume"
  > let[@inline always] or_else x y = match x with Some _ -> x | None -> y
  > let[@inline always] map f = function Some x -> Some (f x) | None -> None
  > let[@inline never] mapped x f = consume [|or_else (map f x) None|]
  > let[@inline never] change b = if b then ignore (install ()); 3
  > let callback () = mapped (Some 1) (fun x -> ignore (install ()); x)
  > type obj
  > external get : obj -> int = "field" [@@mel.get]
  > let getter obj = mapped (Some obj) (fun x -> get x)
  > let fallback b = consume [|None; or_else (Some 2) (Some (change b))|]
  > ML
  $ sed 's/inline never/inline always/' plain.ml > run.ml
  $ dune build @melange
  $ cd _build/default/out
  $ node <<'JS'
  > const obj = {get field() { return globalThis.install(); }};
  > for (const m of [require('./plain.js'), require('./run.js')]) {
  >   for (const [f, x] of [[m.callback], [m.fallback, true], [m.getter, obj]]) {
  >     let calls = 0;
  >     globalThis.consume = () => -1;
  >     globalThis.install = () => { ++calls; globalThis.consume = xs => xs.length; return 42; };
  >     console.log(f(x), calls);
  >   }
  > }
  > JS
  1 1
  -1 1
  1 1
  -1 1
  2 1
  -1 1

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange))' > dune
  $ cat > run.ml <<'ML'
  > type key = { x : int Js.null }
  > let check name make =
  >   let t = Hashtbl.create 1 in
  >   try Hashtbl.add t (make ()) 7; Js.log2 name (Hashtbl.find t (make ()))
  >   with Js.Exn.Error e -> Js.log2 name (Js.Exn.name e)
  > let () =
  >   check "null" (fun () -> Js.null);
  >   check "record" (fun () -> { x = Js.null });
  >   check "array" (fun () -> [| None; Some Js.null |]);
  >   check "undefined" (fun () -> Js.undefined)
  > ML
  $ dune build @melange
  $ node _build/default/out/run.js
  null TypeError
  record TypeError
  array TypeError
  undefined 7

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ cat > run.ml <<'ML'
  > type node = { nodes : node array }
  > let self () = let rec xs = [|{nodes = xs}|] in xs
  > let mutual () = let rec x = {nodes = xs} and xs = [|x|] in xs
  > let check name make =
  >   match make () with
  >   | xs -> Js.log3 name (Js.Array.isArray xs) (xs.(0).nodes == xs)
  >   | exception Js.Exn.Error e -> Js.log2 name (Js.Exn.name e)
  > let () = check "self" self
  > let () = check "mutual" mutual
  > ML
  $ dune build @melange
  $ node _build/default/out/run.js
  self ReferenceError
  mutual ReferenceError

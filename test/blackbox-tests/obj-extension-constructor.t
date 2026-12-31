  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.8)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange))' > dune
  $ cat > repro.ml <<'ML'
  > type t = ..
  > type t += Heading of int | Blank
  > module E = Obj.Extension_constructor
  > let check heading =
  >   print_endline (E.name heading);
  >   assert (heading == [%extension_constructor Heading]);
  >   assert (E.id heading = E.id (E.of_val (Heading 2)));
  >   assert (E.id heading <> E.id (E.of_val Blank));
  >   print_endline (E.name (E.of_val Not_found));
  >   assert (Type.Id.uid (Type.Id.make ()) <> Type.Id.uid (Type.Id.make ()));
  >   match E.of_val "Heading" with
  >   | exception Invalid_argument _ -> ()
  >   | _ -> assert false
  > let () =
  >   match E.of_val (Heading 1) with
  >   | exception Invalid_argument msg -> Js.log2 "Invalid_argument" msg
  >   | heading -> check heading
  > ML
  $ dune build @melange
  $ node _build/default/out/repro.js
  Invalid_argument Obj.extension_constructor

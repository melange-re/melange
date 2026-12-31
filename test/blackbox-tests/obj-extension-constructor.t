`Obj.Extension_constructor.of_val` should recover the constructor of an
extensible variant that carries a payload (#2260).

  $ . ./setup.sh
  $ cat > dune-project <<EOF
  > (lang dune 3.8)
  > (using melange 0.1)
  > EOF

  $ cat > dune <<EOF
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange))
  > EOF

Both `Heading` values should have the same constructor ID. `Blank` should
have a different ID.

  $ cat > repro.ml <<EOF
  > type t = ..
  > type t += Heading of int | Blank
  > let () =
  >   let open Obj.Extension_constructor in
  >   match of_val (Heading 1) with
  >   | exception Invalid_argument msg -> Js.log2 "Invalid_argument" msg
  >   | heading ->
  >       print_endline (name heading);
  >       assert (heading == [%extension_constructor Heading]);
  >       assert (id heading = id (of_val (Heading 2)));
  >       assert (id heading <> id (of_val Blank))
  > EOF

  $ dune build @melange
  $ node _build/default/out/repro.js
  Invalid_argument Obj.extension_constructor

Predefined exceptions are extension constructors. Passing a plain string
with the same name should still raise `Invalid_argument`.

  $ cat > exceptions.ml <<EOF
  > let show value =
  >   match Obj.Extension_constructor.of_val value with
  >   | exception Invalid_argument msg -> Js.log2 "Invalid_argument" msg
  >   | slot -> print_endline (Obj.Extension_constructor.name slot)
  > let () =
  >   show Not_found;
  >   show "Not_found"
  > EOF

  $ dune build @melange
  $ node _build/default/out/exceptions.js
  Invalid_argument Obj.extension_constructor
  Invalid_argument Obj.extension_constructor

`Type.Id.uid` uses `[%extension_constructor]` directly. Each call to
`Type.Id.make` should give a fresh ID even though the constructor name
is always `Id`.

  $ cat > uid.ml <<EOF
  > let () =
  >   let a = Type.Id.make () in
  >   let b = Type.Id.make () in
  >   Js.log (Type.Id.uid a <> Type.Id.uid b)
  > EOF

  $ dune build @melange
  $ node _build/default/out/uid.js
  false

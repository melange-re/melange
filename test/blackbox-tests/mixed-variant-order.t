The ordering of remapped constructors must agree with polymorphic compare,
including when zero is on the left of a comparison.

  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (target out) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ cat > run.ml <<'EOF'
  > type t = Missing [@mel.as undefined] | Null [@mel.as null]
  >        | Zero [@mel.as 0] | Two [@mel.as 2] | Text [@mel.as "1"]
  > let check (x : t) y =
  >   Js.log (compare x y, compare y x, x < y, compare x y < 0, 0 > compare x y,
  >           min x y = x && max y x = y)
  > let () =
  >   check Missing Two;
  >   check Null Zero;
  >   check Two Text
  > module Hidden : sig type t [@@immediate] val a : t val b : t end = struct
  >   type nonrec t = t
  >   let a, b = Missing, Two
  > end
  > let () = Js.log (0 > compare Hidden.a Hidden.b)
  > EOF
  $ dune build @melange
  $ node _build/default/out/run.js
  [ 1, 1, false, false, false, false ]
  [ 1, 1, false, false, false, false ]
  [ 1, -1, false, false, false, false ]
  false

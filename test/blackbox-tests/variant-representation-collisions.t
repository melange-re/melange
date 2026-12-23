A folded match and a runtime match on B should agree, and A and B should differ.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > type t = A [@mel.as 1] | B
  > let name = function A -> "A" | B -> "B"
  > let () = Js.log (name B, name (Sys.opaque_identity B), A = B)
  > EOF
  $ melc input.ml -o input.js && node input.js
  File "input.ml", line 1, characters 25-26:
  1 | type t = A [@mel.as 1] | B
                               ^
  Error: Constructors A and B have the same JavaScript representation
  [2]

Check explicit aliases in interfaces and a local type inside an argument.

  $ for tag in '"x"' false null undefined; do
  >   echo "type t = A [@mel.as $tag] | B [@mel.as $tag]" > invalid.mli
  >   melc --mel-cmi-only invalid.mli
  > done
  File "invalid.mli", line 1, characters 27-28:
  1 | type t = A [@mel.as "x"] | B [@mel.as "x"]
                                 ^
  Error: Constructors A and B have the same JavaScript representation
  File "invalid.mli", line 1, characters 29-30:
  1 | type t = A [@mel.as false] | B [@mel.as false]
                                   ^
  Error: Constructors A and B have the same JavaScript representation
  File "invalid.mli", line 1, characters 28-29:
  1 | type t = A [@mel.as null] | B [@mel.as null]
                                  ^
  Error: Constructors A and B have the same JavaScript representation
  File "invalid.mli", line 1, characters 33-34:
  1 | type t = A [@mel.as undefined] | B [@mel.as undefined]
                                       ^
  Error: Constructors A and B have the same JavaScript representation
  [2]

  $ cat > local.ml <<'EOF'
  > let () = ignore (
  >   let module M = struct
  >     type t = A of int [@mel.as 1] | B of {x : int}
  >   end in M.A 0 = M.B {x=0})
  > EOF
  $ melc --mel-cmi-only local.ml
  File "local.ml", line 3, characters 36-37:
  3 |     type t = A of int [@mel.as 1] | B of {x : int}
                                          ^
  Error: Constructors A and B have the same JavaScript representation
  [2]

Constants and blocks have independent tags. The string "1" differs from 1.

  $ cat > valid.ml <<'EOF'
  > type t = A [@mel.as 1] | B [@mel.as 0] | C [@mel.as "1"]
  >        | D of int [@mel.as 1] | E of {x:int} [@mel.as 0]
  > let name = function A -> "A" | B -> "B" | C -> "C" | D _ -> "D" | E _ -> "E"
  > let () = Js.log (name A, name B, name C, name (D 2), name (E {x=3}))
  > let () = Js.log (Js.Array.map ~f:name [| A; B; C; D 2; E {x=3} |])
  > EOF
  $ melc valid.ml -o valid.js && node valid.js
  [ 'A', 'B', 'C', 'D', 'E' ]
  [ 'A', 'B', 'C', 'D', 'E' ]

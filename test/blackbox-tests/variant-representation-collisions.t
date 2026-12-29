A folded match and a runtime match on B should agree, and A and B should differ.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > type t = A [@mel.as 1] | B
  > let name = function A -> "A" | B -> "B"
  > let () = Js.log (name B, name (Sys.opaque_identity B), A = B)
  > EOF
  $ melc input.ml -o input.js && node input.js
  [ 'B', 'A', true ]

Check explicit aliases in interfaces and a local type inside an argument.

  $ for tag in '"x"' false null undefined; do
  >   echo "type t = A [@mel.as $tag] | B [@mel.as $tag]" > invalid.mli
  >   melc --mel-cmi-only invalid.mli
  > done

  $ cat > local.ml <<'EOF'
  > let () = ignore (
  >   let module M = struct
  >     type t = A of int [@mel.as 1] | B of {x : int}
  >   end in M.A 0 = M.B {x=0})
  > EOF
  $ melc --mel-cmi-only local.ml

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

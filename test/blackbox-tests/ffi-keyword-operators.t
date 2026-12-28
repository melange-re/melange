Operator calls need an operand, including through a function type alias.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > type fn = int -> string
  > external direct : int -> string = "typeof"
  > external alias : fn = "typeof"
  > let () = Js.log (direct 1, alias 2)
  > ML
  $ melc -ppx melppx -o run.js run.ml && cat run.js && node run.js
  File "run.ml", line 2, characters 0-42:
  2 | external direct : int -> string = "typeof"
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "typeof"
  [2]
  $ for ty in int 'unit -> string'; do
  >   echo "external invalid : $ty = \"typeof\"" > invalid.ml
  >   melc -ppx melppx --mel-cmi-only invalid.ml
  > done
  File "invalid.ml", line 1, characters 0-33:
  1 | external invalid : int = "typeof"
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "typeof"
  File "invalid.ml", line 1, characters 0-44:
  1 | external invalid : unit -> string = "typeof"
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "typeof"
  [2]

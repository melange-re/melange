Renaming a field frees its JavaScript name for another field.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > type t = { a : int [@mel.as "b"]; b : string [@mel.as "a"] }
  > let swap r = { r with a = r.a + 1 }
  > let () = Js.log (swap { a = 1; b = "two" })
  > ML
  $ melc run.ml -o run.js && node run.js
  { b: 2, a: 'two' }

  $ echo 'type t = A of { x : int [@mel.as "y"]; z : int [@mel.as "x"] }' > inline.mli
  $ melc --mel-cmi-only inline.mli

Duplicate source labels and duplicate JavaScript keys are still errors.

  $ echo 'type t = { x : int [@mel.as "a"]; x : int [@mel.as "b"] }' > source.ml
  $ melc --mel-cmi-only source.ml
  File "source.ml", line 1, characters 34-35:
  1 | type t = { x : int [@mel.as "a"]; x : int [@mel.as "b"] }
                                        ^
  Error: Two labels are named x
  [2]
  $ echo 'type t = { x : int [@mel.as "a"]; y : int [@mel.as "a"] }' > keys.ml
  $ melc --mel-cmi-only keys.ml
  File "keys.ml", line 1, characters 44-50:
  1 | type t = { x : int [@mel.as "a"]; y : int [@mel.as "a"] }
                                                  ^^^^^^
  Error: Two labels are named a
  [2]

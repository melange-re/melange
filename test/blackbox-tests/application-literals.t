Validate literals inside arguments to operators and ordinary functions.

  $ . ./setup.sh
  $ cat > native.ml << EOF
  > let matches x = x = Some 1n
  > EOF
  $ melc -o native.js native.ml
  File "native.ml", line 1, characters 25-27:
  1 | let matches x = x = Some 1n
                               ^^
  Error: `nativeint' is not currently supported in Melange. The `n' suffix cannot be used.
  [2]

  $ cat > overflow.ml << EOF
  > let id x = x
  > let n = id 4294967296
  > EOF
  $ melc -w +107 -warn-error +107 -o overflow.js overflow.ml
  File "overflow.ml", line 2, characters 11-21:
  2 | let n = id 4294967296
                 ^^^^^^^^^^
  Error (warning 107 [melange-literal-int-overflow]): Integer literal exceeds the range of representable integers of type int
  [2]

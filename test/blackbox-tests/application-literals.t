Validate literals inside arguments to operators and ordinary functions.

  $ . ./setup.sh
  $ cat > native.ml << EOF
  > let matches x = x = Some 1n
  > EOF
  $ melc -o native.js native.ml
  melc: internal error, uncaught exception:
        File "./lam_constant_convert.cppo.ml", line 110, characters 25-31: Assertion failed
        
  [125]

  $ cat > overflow.ml << EOF
  > let id x = x
  > let n = id 4294967296
  > EOF
  $ melc -w +107 -warn-error +107 -o overflow.js overflow.ml

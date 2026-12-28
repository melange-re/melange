The result annotation refers to the module unpacked by the pattern.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > module type S = sig type t = string val v : t end
  > module M = struct type t = int end
  > type packed = Packed of (module S)
  > let rec f p again =
  >   match p with
  >   | Packed (module M) -> ((if again then f p false ^ "!" else M.v) : M.t)
  > ML
  $ melc -color never -o run.js run.ml
  File "run.ml", line 6, characters 41-50:
  6 |   | Packed (module M) -> ((if again then f p false ^ "!" else M.v) : M.t)
                                               ^^^^^^^^^
  Error: This expression has type M/2.t = int
         but an expression was expected of type string
         File "run.ml", line 6, characters 19-20:
           Definition of module M
         File "run.ml", line 2, characters 0-34:
           Definition of module M/2
  [2]

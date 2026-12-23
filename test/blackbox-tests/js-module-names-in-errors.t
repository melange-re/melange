  $ . ./setup.sh

  $ cat > x.ml <<EOF
  > let _ = string_of_int (Js.Date.fromFloat 33.)
  > EOF
  $ melc x.ml
  File "x.ml", line 1, characters 22-45:
  1 | let _ = string_of_int (Js.Date.fromFloat 33.)
                            ^^^^^^^^^^^^^^^^^^^^^^^
  Error: This expression has type Js.Date.t
         but an expression was expected of type int
  [2]

When Js is shadowed, the printer sees Js__OO and should still show the
method and callback annotations.

  $ cat > shadow.ml <<'EOF'
  > let choose flag
  >     (meth : int -> unit [@mel.meth])
  >     (callback : int -> unit [@mel.this]) =
  >   let module Js = struct end in
  >   if flag then meth else callback
  > EOF
  $ melc -short-paths -ppx melppx shadow.ml
  File "shadow.ml", line 5, characters 25-33:
  5 |   if flag then meth else callback
                               ^^^^^^^^
  Error: The value callback has type (int -> unit [@mel.this])
         but an expression was expected of type (int -> unit [@mel.meth])
  [2]

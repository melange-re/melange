An inline record field overwrites the constructor tag. The match should return "hello".

  $ . ./setup.sh
  $ cat > run.ml <<'EOF'
  > type t = A of { x : string [@mel.as "TAG"] } | B of int
  > let read = function A { x } -> x | B _ -> "B"
  > let () = Js.log (read (Sys.opaque_identity (A { x = "hello" })))
  > EOF
  $ melc run.ml -o run.js && node run.js
  File "run.ml", line 1, characters 16-42:
  1 | type t = A of { x : string [@mel.as "TAG"] } | B of int
                      ^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Inline record field x conflicts with the JavaScript tag "TAG"
  [2]

A custom tag can collide with a named or positional field. Extensions and
exceptions store the constructor identity in MEL_EXN_ID.

  $ echo 'type t = A of { kind : int } | B [@@mel.tag "kind"]' > custom.mli
  $ melc --mel-cmi-only custom.mli
  File "custom.mli", line 1, characters 16-26:
  1 | type t = A of { kind : int } | B [@@mel.tag "kind"]
                      ^^^^^^^^^^
  Error: Inline record field kind conflicts with the JavaScript tag "kind"
  [2]
  $ echo 'type t = A of int | B of int [@@mel.tag "_0"]' > tuple.ml
  $ melc --mel-cmi-only tuple.ml
  File "tuple.ml", line 1, characters 9-17:
  1 | type t = A of int | B of int [@@mel.tag "_0"]
               ^^^^^^^^
  Error: Argument 1 of constructor A conflicts with the JavaScript tag "_0"
  [2]
  $ echo 'type t = [] | (::) of int * t | Other of int [@@mel.tag "hd"]' > tagged.ml
  $ melc --mel-cmi-only tagged.ml
  File "tagged.ml", line 1, characters 12-29:
  1 | type t = [] | (::) of int * t | Other of int [@@mel.tag "hd"]
                  ^^^^^^^^^^^^^^^^^
  Error: Argument 1 of constructor :: conflicts with the JavaScript tag "hd"
  [2]
  $ echo 'type t = .. type t += A of { x : int [@mel.as "MEL_EXN_ID"] }' > ext.ml
  $ melc --mel-cmi-only ext.ml
  File "ext.ml", line 1, characters 29-59:
  1 | type t = .. type t += A of { x : int [@mel.as "MEL_EXN_ID"] }
                                   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Inline record field x conflicts with the JavaScript tag "MEL_EXN_ID"
  [2]
  $ echo 'exception E of { x : int [@mel.as "MEL_EXN_ID"] }' > exn.ml
  $ melc --mel-cmi-only exn.ml
  File "exn.ml", line 1, characters 17-47:
  1 | exception E of { x : int [@mel.as "MEL_EXN_ID"] }
                       ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Inline record field x conflicts with the JavaScript tag "MEL_EXN_ID"
  [2]

Only the emitted tag key is reserved. Unboxed values and ordinary list
cells have no tag.

  $ cat > valid.ml <<'EOF'
  > type t = Foo of { x : string [@mel.as "Foo"] } | B of int
  > type u = U of { x : string [@mel.as "TAG"] } [@@unboxed]
  > type v = V of { kind : string [@mel.as "TAG"] } [@@mel.tag "kind"]
  > type xs = [] | (::) of int * xs [@@mel.tag "hd"]
  > let () = Js.log (Foo { x = "ok" }, U { x = "ok" }, V { kind = "ok" })
  > EOF
  $ melc valid.ml -o valid.js && node valid.js
  [ { TAG: 0, Foo: 'ok' }, 'ok', { kind: 0, TAG: 'ok' } ]

A functor can extend a type that turns out to be exn. Error is ordinary
payload data, but MEL_EXN_ID still holds the constructor.

  $ mkdir functors && cd functors
  $ printf '%s\n' '(lang dune 3.20)' '(using melange 1.0)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ cat > functor_exn.ml <<'ML'
  > module Make (T : sig type t = .. end) = struct
  >   type T.t += X of { x : int [@mel.as "Error"] }
  > end
  > module M = struct type t = exn = .. end
  > module F = Make (M)
  > let () = Js.log (try raise (F.X {x = 42}) with F.X {x} -> x | _ -> -1)
  > ML
  $ dune build @melange && node _build/default/out/functor_exn.js
  42
  $ sed 's/"Error"/"MEL_EXN_ID"/' functor_exn.ml > clash.ml
  $ dune build @melange && node _build/default/out/clash.js
  File "clash.ml", line 2, characters 21-51:
  2 |   type T.t += X of { x : int [@mel.as "MEL_EXN_ID"] }
                           ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Inline record field x conflicts with the JavaScript tag "MEL_EXN_ID"
  [1]

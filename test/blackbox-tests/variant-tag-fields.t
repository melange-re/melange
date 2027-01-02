An inline record field overwrites the constructor tag. The match should return "hello".

  $ . ./setup.sh
  $ cat > run.ml <<'EOF'
  > type t = A of { x : string [@mel.as "TAG"] } | B of int
  > let read = function A { x } -> x | B _ -> "B"
  > let () = Js.log (read (Sys.opaque_identity (A { x = "hello" })))
  > EOF
  $ melc run.ml -o run.js && node run.js
  B

A custom tag can collide with a named or positional field. Extensions and
exceptions store the constructor identity in MEL_EXN_ID.

  $ echo 'type t = A of { kind : int } | B [@@mel.tag "kind"]' > custom.mli
  $ melc --mel-cmi-only custom.mli
  $ echo 'type t = A of int | B of int [@@mel.tag "_0"]' > tuple.ml
  $ melc --mel-cmi-only tuple.ml
  $ echo 'type t = [] | (::) of int * t | Other of int [@@mel.tag "hd"]' > tagged.ml
  $ melc --mel-cmi-only tagged.ml
  $ echo 'type t = .. type t += A of { x : int [@mel.as "MEL_EXN_ID"] }' > ext.ml
  $ melc --mel-cmi-only ext.ml
  $ echo 'exception E of { x : int [@mel.as "MEL_EXN_ID"] }' > exn.ml
  $ melc --mel-cmi-only exn.ml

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
  -1

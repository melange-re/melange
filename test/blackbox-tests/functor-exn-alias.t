An anonymous argument makes signature checking see T.t as exn.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.20)' '(using melange 1.0)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ cat > run.ml <<'ML'
  > module Make (T : sig type t = .. end) = struct type T.t += X of int end
  > module F = Make (struct type t = exn = .. end)
  > let () = Js.log (try raise (F.X 42) with F.X n -> n)
  > ML
  $ dune build @melange && node _build/default/out/run.js
  42

A matching constructor name still requires the same extended type and payload.

  $ cat > unrelated.ml <<'ML'
  > module M = struct type t = .. type t += X of int end
  > module F : sig exception X of int end = M
  > ML
  $ melc --mel-cmi-only unrelated.ml 2>err
  [2]
  $ cat > payload.ml <<'ML'
  > module M = struct type t = exn = .. type t += X of string end
  > module F : sig exception X of int end = M
  > ML
  $ melc --mel-cmi-only payload.ml 2>err
  [2]

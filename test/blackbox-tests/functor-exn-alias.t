An anonymous argument makes signature checking see T.t as exn.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > module Make (T : sig type t = .. end) = struct type T.t += X of int end
  > module F = Make (struct type t = exn = .. end)
  > let () = Js.log (try raise (F.X 42) with F.X n -> n)
  > ML
  $ melc -o run.js run.ml && node run.js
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

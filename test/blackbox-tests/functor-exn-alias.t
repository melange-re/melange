An anonymous argument makes signature checking see T.t as exn.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > module Make (T : sig type t = .. end) = struct type T.t += X of int end
  > module F = Make (struct type t = exn = .. end)
  > let () = Js.log (try raise (F.X 42) with F.X n -> n)
  > ML
  $ melc -o run.js run.ml && node run.js
  >> Fatal error: nondep_supertype not included in original module type
  melc: internal error, uncaught exception:
        Melange_compiler_libs__Misc.Fatal_error
        
  [125]

[@mel.open] must ignore a shadowed bool, Js and Obj, but keep the caller's
Primitive in the pattern, guard and body. The handlers should return 42, 1 and 1.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ cat > input.ml <<'EOF'
  > [@@@warning "-32"]
  > type bool = Flag
  > module Primitive = struct
  >   exception Hit of int
  >   let guard n = n > 0
  >   let run n = n + 1
  > end
  > let handle = function [@mel.open]
  >   | Primitive.Hit n when Primitive.guard n -> Primitive.run n
  > let baseline = handle (Primitive.Hit 41)
  > let shadow_js =
  >   let module Js = struct
  >     module Exn = struct let isCamlExceptionOrOpenVariant _ = false end
  >   end in
  >   (function [@mel.open] Not_found -> 1) Not_found
  > let shadow_obj =
  >   let module Obj = struct let magic _ = Invalid_argument "intercepted" end in
  >   (function [@mel.open] Not_found -> 1 | Invalid_argument _ -> 2) Not_found
  > module Caml_array = struct let get _ _ = 99 end
  > let get a i = a.(i)
  > EOF
  $ dune build @melange
  $ node <<'EOF'
  > const m = require('./_build/default/out/input.js');
  > console.log(m.baseline, m.shadow_js, m.shadow_obj, m.get([7], 0));
  > EOF
  42 undefined 2 7

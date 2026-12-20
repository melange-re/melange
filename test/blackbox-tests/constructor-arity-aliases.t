A constructor may have an abstract or aliased result. A function-valued
constructor needs explicit arguments, even when used as a value.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.13)' '(using melange 0.1)' > dune-project
  $ cat > dune <<'EOF'
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange.js)
  >  (preprocess (pps melange.ppx))
  >  (runtime_deps pair.cjs))
  > EOF
  $ cat > pair.cjs <<'JS'
  > module.exports = class Pair {
  >   constructor(...args) { this.args = args; }
  > };
  > JS
  $ cat > controls.ml <<'ML'
  > type pair
  > type alias = pair
  > external instance : pair = "Pair" [@@mel.new]
  > external aliased : alias = "Pair" [@@mel.new]
  > external imported : pair = "./pair.cjs" [@@mel.module] [@@mel.new]
  > external make : int -> int -> pair = "Pair" [@@mel.new]
  > external empty : unit -> pair = "Pair" [@@mel.new]
  > external ignored : (int [@mel.ignore]) -> pair = "Pair" [@@mel.new]
  > external constant : (_ [@mel.as 7]) -> unit -> pair = "Pair" [@@mel.new]
  > let instances = [|instance; aliased; imported|]
  > let value = make
  > let partial x = make x
  > let call f = f 1 2
  > let extras () = [|empty (); ignored 5; constant ()|]
  > ML
  $ dune build @melange
  $ node <<'JS'
  > globalThis.Pair = require('./_build/default/out/pair.cjs');
  > const m = require('./_build/default/out/controls.js');
  > console.log(m.instances.map(x => x instanceof Pair && x.args.length === 0));
  > console.log(m.call(m.value).args, m.partial(3)(4).args, m.extras().map(x => x.args));
  > JS
  [ true, true, true ]
  [ 1, 2 ] [ 3, 4 ] [ [], [], [ 7 ] ]

A function alias should be rejected before it can construct a Pair at load time.

  $ check_constructor () {
  >   cat > input.ml <<ML
  > type pair
  > type maker = int -> int -> pair
  > external make : maker = $1 [@@mel.new]
  > let value = make
  > let partial x = make x
  > let call x y = make x y
  > ML
  >   melc -ppx melppx -o input.js input.ml
  > }
  $ check_constructor '"Pair"'
  File "input.ml", line 3, characters 0-42:
  3 | external make : maker = "Pair" [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.new]' requires explicit argument types for a function-valued external
  [2]
  $ check_constructor '"Pair" [@@mel.module "./pair.cjs"]'
  File "input.ml", line 3, characters 0-70:
  3 | external make : maker = "Pair" [@@mel.module "./pair.cjs"] [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.new]' requires explicit argument types for a function-valued external
  [2]
  $ check_constructor '"Pair" [@@mel.module "./pair.cjs"] [@@mel.scope "nested"]'
  File "input.ml", line 3, characters 0-93:
  3 | external make : maker = "Pair" [@@mel.module "./pair.cjs"] [@@mel.scope "nested"] [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.new]' requires explicit argument types for a function-valued external
  [2]
  $ check_constructor '"./pair.cjs" [@@mel.module]'
  File "input.ml", line 3, characters 0-63:
  3 | external make : maker = "./pair.cjs" [@@mel.module] [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.new]' requires explicit argument types for a function-valued external
  [2]

Uncurried aliases and signatures need the same check.

  $ cat > uncurried.ml <<'ML'
  > type pair
  > type maker = (int -> int -> pair [@u])
  > external make : maker = "Pair" [@@mel.new]
  > let call x y = (make x y [@u])
  > ML
  $ melc -ppx melppx -o uncurried.js uncurried.ml
  File "uncurried.ml", line 3, characters 0-42:
  3 | external make : maker = "Pair" [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.new]' requires explicit argument types for a function-valued external
  [2]
  $ cat > controls.mli <<'ML'
  > type pair
  > type alias = pair
  > external instance : pair = "Pair" [@@mel.new]
  > external aliased : alias = "Pair" [@@mel.new]
  > external empty : unit -> pair = "Pair" [@@mel.new]
  > ML
  $ melc -ppx melppx -c controls.mli
  $ cat > input.mli <<'ML'
  > type pair
  > type maker = unit -> pair
  > external make : maker = "Pair" [@@mel.new]
  > ML
  $ melc -ppx melppx -c input.mli
  File "input.mli", line 3, characters 0-42:
  3 | external make : maker = "Pair" [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.new]' requires explicit argument types for a function-valued external
  [2]

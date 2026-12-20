Ordinary externals preserve arity through aliases and stay callable as values.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ cat > dune <<'EOF'
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange.js)
  >  (preprocess (pps melange.ppx))
  >  (runtime_deps arity.cjs)
  >  (module_systems (commonjs js) (es6 mjs)))
  > EOF
  $ cat > arity.cjs <<'JS'
  > function combine(a, b) {
  >   if (arguments.length !== 2) throw Error('expected two arguments');
  >   globalThis.calls++;
  >   return a * 10 + b;
  > }
  > module.exports = combine;
  > module.exports.combine = combine;
  > module.exports.default = combine;
  > JS
  $ cat > input.ml <<'ML'
  > type binary = (int -> int -> int [@u])
  > type ('a, 'b) fn = ('a -> 'b [@u])
  > type curried = int -> int -> int
  > external alias : binary = "combine"
  > external direct : (int -> int -> int [@u]) = "combine"
  > external unary_alias : (int, int) fn = "unary"
  > external unary_direct : (int -> int [@u]) = "unary"
  > external curried_alias : curried = "combine"
  > external curried_direct : int -> int -> int = "combine"
  > external scoped : binary = "combine" [@@mel.scope "arityScope"]
  > external named : binary = "combine" [@@mel.module "./arity.cjs"]
  > external named_direct : (int -> int -> int [@u]) = "combine" [@@mel.module "./arity.cjs"]
  > external default : binary = "default" [@@mel.module "./arity.cjs"]
  > external default_direct : (int -> int -> int [@u]) = "default" [@@mel.module "./arity.cjs"]
  > external optional : ?x:int -> y:int -> unit -> int = "optionalArity"
  > let values = [|alias; direct; named; default|]
  > let run x y =
  >   [| (alias x y [@u]); (direct x y [@u]); curried_alias x y; curried_direct x y;
  >      (scoped x y [@u]); (named x y [@u]); (named_direct x y [@u]);
  >      (default x y [@u]); (default_direct x y [@u]) |],
  >   ((unary_alias x [@u]), (unary_direct x [@u])),
  >   (optional ~y (), optional ~x:7 ~y ())
  > ML
  $ dune build @melange
  $ node --input-type=module <<'JS'
  > import combine from './_build/default/out/arity.cjs';
  > globalThis.combine = combine;
  > globalThis.arityScope = {combine};
  > globalThis.unary = (...args) => { calls++; return args.length === 1 ? args[0] + 10 : -1; };
  > globalThis.optionalArity = (...args) => args.length === 2 ? (args[0] ?? 0) * 10 + args[1] : -1;
  > for (const ext of ['js', 'mjs']) {
  >   globalThis.calls = 0;
  >   const m = await import('./_build/default/out/input.' + ext);
  >   console.log(ext, calls, m.values.every(f => f === combine));
  >   const [binary, unary, optional] = m.run(2, 3);
  >   console.log(binary.every(x => x === 23), unary, optional, 'calls', calls);
  > }
  > JS
  js 0 true
  true [ 12, 12 ] [ 3, 73 ] calls 11
  mjs 0 true
  true [ 12, 12 ] [ 3, 73 ] calls 11

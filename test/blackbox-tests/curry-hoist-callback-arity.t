A callback of unknown arity uses Curry to handle staged and partial applications.

  $ . ./setup.sh
  $ cat > dune-project <<'EOF'
  > (lang dune 3.13)
  > (using melange 0.1)
  > EOF
  $ cat > dune <<'EOF'
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange.js)
  >  (preprocess (pps melange.ppx))
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let staged : int -> int -> int =
  >   [%raw {|function (a) { return function (b) { return a * b; }; }|}]
  > let nested : int -> int -> int -> int =
  >   [%raw {|function (a) { return function (b, c) { return a + b + c; }; }|}]
  > let wide a b c = a + b + c
  > let zero : unit -> int = [%raw {|function () { return arguments.length; }|}]
  > let sum (f : int -> int -> int) n =
  >   let total = ref 0 in
  >   for i = 1 to n do
  >     total := !total + f i 10
  >   done;
  >   !total
  > let rec triples f n acc =
  >   if n = 0 then acc else triples f (n - 1) (acc + f n 1 100)
  > let rec count f n acc = if n = 0 then acc else count f (n - 1) (acc + f ())
  > let rec pairs f n acc =
  >   if n = 0 then acc
  >   else
  >     let partial = f n 1 in
  >     pairs f (n - 1) (acc + partial 100 + partial 200)
  > let result =
  >   [| sum staged 3;
  >      triples nested 2 0;
  >      count zero 3 0;
  >      pairs wide 2 0 |]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\.[[:alnum:]_]+\([^()]*\)' _build/default/out/input.js
  Curry._2(f, i, 10)
  Curry._3(f, n, 1, 100)
  Curry._1(f, undefined)
  Curry._2(f, n, 1)
  Curry._1(partial, 100)
  Curry._1(partial, 200)

  $ cat > check.mjs <<'EOF'
  > import assert from 'node:assert/strict';
  > const { result } = await import(process.argv[2]);
  > assert.deepEqual(result, [60, 205, 3, 610]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [60,205,3,610]
  $ node check.mjs ./_build/default/out/input.mjs
  [60,205,3,610]

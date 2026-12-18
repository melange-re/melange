Successive calls through the same callback can return functions with
different runtime arities.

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
  >  (compile_flags :standard --mel-no-cross-module-opt)
  >  (module_systems (commonjs js) (esm mjs)))
  > EOF
  $ cat > input.ml <<'EOF'
  > let collect f n =
  >   let acc = ref 0 in
  >   for i = 1 to n do
  >     acc := 100 * !acc + f i 2 3
  >   done;
  >   !acc
  > let result =
  >   let trace = ref 0 in
  >   let callback i =
  >     trace := !trace * 10 + i;
  >     match i with
  >     | 2 ->
  >         fun a ->
  >           trace := !trace * 10 + a + 5;
  >           fun b -> 10 * i + a * b
  >     | _ -> fun a b -> 10 * i + a + b
  >   in
  >   let total = collect callback 3 in
  >   let calls = ref 0 in
  >   let rec fold f i acc =
  >     if i = 0 then acc else fold f (i - 1) (acc + f i 2 3 4)
  >   in
  >   let digits a b c d = 1000 * a + 100 * b + 10 * c + d in
  >   let two =
  >     fold (fun a b -> incr calls; fun c -> incr calls; fun d -> digits a b c d) 2 0
  >   in
  >   let three =
  >     fold (fun a b c -> incr calls; fun d -> digits d c b a) 2 0
  >   in
  >   [|total; !trace; two; three; !calls|]
  > EOF
  $ dune build @melange
  $ grep -Eo 'Curry\.stage[23]_4' _build/default/out/input.js
  Curry.stage3_4
  Curry.stage2_4
  $ cat > check.mjs <<'EOF'
  > const { result } = await import(process.argv[2]);
  > console.log(JSON.stringify(result));
  > EOF
  $ node check.mjs ./_build/default/out/input.js
  [152635,1273,3468,8643,6]
  $ node check.mjs ./_build/default/out/input.mjs
  [152635,1273,3468,8643,6]

Arguments are evaluated before entering the callee’s handler, even when
the callee is inlined or ignores the argument.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > let[@inline always] protect x = try x with _ -> false
  > type view = { x : bool }
  > let field {x} = protect x
  > let control a = (Sys.opaque_identity protect) a.(0)
  > let array a = protect a.(0)
  > let string s = protect (s.[0] = 'a')
  > let bytes b = protect (Bytes.get b 0 = 'a')
  > let wide s = protect (String.get_uint16_ne s 0 = 0)
  > let unused a = (fun _ -> false) a.(0)
  > ML
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (emit_stdlib false) (libraries melange.js))' > dune
  $ dune build @melange
  $ node <<'JS'
  > const t = require('./_build/default/out/run.js');
  > const field = {get x() { throw new Error('getter'); }};
  > const inputs = {field, control: [], array: [], string: '', bytes: [], wide: '', unused: []};
  > for (const [name, arg] of Object.entries(inputs)) {
  >   try { console.log(name, t[name](arg)); }
  >   catch (e) { console.log(name, e.MEL_EXN_ID ?? e.message); }
  > }
  > JS
  field getter
  control Invalid_argument
  array Invalid_argument
  string Invalid_argument
  bytes Invalid_argument
  wide Invalid_argument
  unused Invalid_argument

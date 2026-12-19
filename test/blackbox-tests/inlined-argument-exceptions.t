An argument must raise before entering the callee's handler, even if the
callee is inlined or ignores the argument. All cases should match the control.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > let[@inline always] protect x = try x with _ -> false
  > let control a = (Sys.opaque_identity protect) a.(0)
  > let array a = protect a.(0)
  > let string s = protect (s.[0] = 'a')
  > let bytes b = protect (Bytes.get b 0 = 'a')
  > let wide s = protect (String.get_uint16_ne s 0 = 0)
  > let unused a = (fun _ -> false) a.(0)
  > ML
  $ melc -o run.js run.ml
  $ node <<'JS'
  > const t = require('./run.js');
  > const inputs = {control: [], array: [], string: '', bytes: [], wide: '', unused: []};
  > for (const [name, arg] of Object.entries(inputs)) {
  >   try { console.log(name, t[name](arg)); }
  >   catch (e) { console.log(name, e.MEL_EXN_ID); }
  > }
  > JS
  control Invalid_argument
  array false
  string false
  bytes false
  wide false
  unused false

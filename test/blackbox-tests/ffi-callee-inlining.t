The argument must run before the wrapper reads the global, method or live import.

  $ . ./setup.sh
  $ cat > helper.mjs <<'EOF'
  > export let hook = x => x + 1;
  > export function install() { hook = x => x + 100; return 1; }
  > EOF
  $ cat > input.ml <<'EOF'
  > external hook : int -> int = "hook"
  > external install : unit -> int = "install"
  > external imported : int -> int = "hook" [@@mel.module "./helper.mjs"]
  > external update : unit -> int = "install" [@@mel.module "./helper.mjs"]
  > type obj
  > external run : obj -> int -> int = "run" [@@mel.send]
  > type view = { x : int }
  > let call x = hook x
  > let call_import x = imported x
  > let send o x = run o x
  > let direct () = let x = install () in hook x
  > let wrapped () = call (install ())
  > let immediate () = (fun x -> hook x) (install ())
  > let higher () = let apply f x = f x in apply hook (install ())
  > let live () = call_import (update ())
  > let method_ o = send o (install ())
  > let field o r = send o r.x
  > EOF
  $ melc -ppx melppx --mel-module-type es6 -o input.mjs input.ml
  $ node --input-type=module <<'EOF'
  > import * as m from './input.mjs';
  > globalThis.install = () => { globalThis.hook = x => x + 100; return 1; };
  > for (const f of [m.direct, m.wrapped, m.immediate, m.higher]) {
  >   globalThis.hook = x => x + 1;
  >   console.log(f.name, f());
  > }
  > console.log("import", m.live());
  > globalThis.hook = x => x + 1;
  > console.log("method", m.method_({get run() { return hook; }}));
  > const r = {x: 1};
  > console.log("field", m.field({get run() { r.x++; return x => x; }}, r));
  > EOF
  direct 101
  wrapped 101
  immediate 101
  higher 101
  import 101
  method 101
  field 1

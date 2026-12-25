ReScript #6459: unit call syntax erases its argument; explicit undefined values retain theirs.
Requires the explicit-argument fixes in #2097; optional-argument omission is covered separately.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (target out) (libraries melange.js) (preprocess (pps melange.ppx)) (compile_flags :standard --mel-cross-module-opt))' > dune
  $ cat > input.ml <<'EOF'
  > external count : unit -> int = "auditCount"
  > external required : 'a Js.undefined -> int = "auditCount"
  > external option : int option -> int = "auditCount"
  > external nested : int option option -> int = "auditCount"
  > external generic : 'a -> int = "auditCount"
  > external labelled : value:unit -> int = "auditCount"
  > external unwrap : ([ `Unit of unit ] [@mel.unwrap]) -> int = "auditCount"
  > external tick : unit -> unit = "auditEffect"
  > external send_unit : 'a -> unit -> int = "count" [@@mel.send]
  > external send_value : 'a -> 'b Js.undefined -> int = "count" [@@mel.send]
  > external new_unit : unit -> < count : int > Js.t = "AuditCtor" [@@mel.new]
  > external new_value : 'a Js.undefined -> < count : int > Js.t = "AuditCtor" [@@mel.new]
  > let empty () = count ()
  > let effectful () = count (tick ())
  > let explicit_undefined () = required Js.undefined
  > let none () = option None
  > let nested_none () = nested (Some None)
  > let explicit_unit () = generic ()
  > let labelled_unit () = labelled ~value:()
  > let payload = `Unit ()
  > let unwrapped v = unwrap (`Unit ()), unwrap v
  > let forward value = generic value
  > let transfer src dst = Js.Array.push ~value:(ignore (Js.Array.pop src)) dst
  > let method_empty receiver = send_unit receiver ()
  > let method_undefined receiver = send_value receiver Js.undefined
  > let construct_empty () = new_unit ()
  > let construct_undefined () = new_value Js.undefined
  > type callback = (unit -> int [@u])
  > external callback : callback = "auditCount"
  > let uncurried_alias () = callback () [@u]
  > EOF
  $ dune build @melange
  $ node <<'EOF'
  > const assert = require("node:assert/strict");
  > let effects = 0;
  > globalThis.auditCount = function() { return arguments.length; };
  > globalThis.auditEffect = () => { effects++; };
  > globalThis.AuditCtor = function() { this.count = arguments.length; };
  > const m = require("./_build/default/out/input.js");
  > for (const name of ["empty", "effectful", "uncurried_alias"]) assert.equal(m[name](), 0, name);
  > assert.equal(effects, 1);
  > for (const name of ["explicit_undefined", "none", "nested_none", "explicit_unit", "labelled_unit"])
  >   assert.equal(m[name](), 1, name);
  > assert.equal(m.forward(undefined), 1);
  > assert.deepEqual(m.unwrapped(m.payload), [1, 1]);
  > const src = [1], dst = [];
  > assert.equal(m.transfer(src, dst), 1);
  > assert.deepEqual([src, dst], [[], [undefined]]);
  > const receiver = {count: function() { assert.equal(this, receiver); return arguments.length; }};
  > assert.equal(m.method_empty(receiver), 0);
  > assert.equal(m.method_undefined(receiver), 1);
  > assert.equal(m.construct_empty().count, 0);
  > assert.equal(m.construct_undefined().count, 1);
  > EOF

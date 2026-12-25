ReScript #6653: cover ffi optional argument counts.
Presence is preserved through argument conversion and runtime omission.

  $ . ./setup.sh
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (emit_stdlib false) (target out) (libraries melange.js) (preprocess (pps melange.ppx)) (module_systems (commonjs js) (es6 mjs)))' > dune
  $ cat > input.ml <<'EOF'
  > external count : ?x:int -> ?y:int -> unit -> int = "auditCount"
  > external opt_undefined : ?x:int Js.undefined -> unit -> int = "auditCount"
  > external opt_unit : ?x:unit -> unit -> int = "auditCount"
  > external required_undefined : int Js.undefined -> int = "auditCount"
  > external ignored_before : (int [@mel.ignore]) -> ?x:int -> unit -> int = "auditCount"
  > external ignored_after : ?x:int -> (int [@mel.ignore]) -> unit -> int = "auditCount"
  > external unit_before : unit -> ?x:int -> unit -> int = "auditCount"
  > external tick : int -> int = "auditTick"
  > external construct : ?x:int -> unit -> < count : int > Js.t = "AuditCtor" [@@mel.new]
  > external send : 'a -> ?x:int -> unit -> int = "count" [@@mel.send]
  > external capture : ?x:'a -> ?y:'b -> unit -> 'c array = "auditCapture"
  > external constant : (_ [@mel.as 7]) -> ?x:int -> unit -> int = "auditCount"
  > external variant : ([ `Tag of int ] [@mel.string]) -> ?x:int -> unit -> int = "auditCount"
  > external opt_variant : ?x:[ `A [@mel.as "alpha"] | `B ] -> unit -> string array = "auditCapture"
  > external get_variant : unit -> [ `A | `B ] option = "auditVariant"
  > external get_option : unit -> int option = "auditOption"
  > external get_unit : unit -> unit option = "auditUnit"
  > let effectful_unit () = opt_unit ?x:(get_unit ()) ()
  > external set_optional : 'a -> ?x:int -> unit = "value" [@@mel.set]
  > let assign_optional receiver x = set_optional receiver ?x
  > let dynamic_unit x = opt_unit ?x ()
  > let dynamic_undefined x = opt_undefined ?x ()
  > let dynamic_capture x y = capture ?x ?y ()
  > let dynamic_construct x = construct ?x ()
  > let dynamic_send receiver x = send receiver ?x ()
  > let effectful_send receiver = send receiver ?x:(get_option ()) ()
  > let dynamic_variant x = opt_variant ?x ()
  > let effectful_variant () = opt_variant ?x:(get_variant ()) ()
  > let inserted_constant () = constant ()
  > let expanded_variant () = variant (`Tag 7) ()
  > let nested_none () = capture ~x:None ()
  > external polymorphic : 'a -> int = "auditCount"
  > external variadic_unit : unit array -> int = "auditCount" [@@mel.variadic]
  > let dynamic_generic x = polymorphic x
  > let generic_unit () = polymorphic ()
  > let literal_unit_array () = variadic_unit [|()|]
  > let dynamic_unit_array values = variadic_unit values
  > let omitted () = count ()
  > let none () = count ?x:None ?y:None ()
  > let some () = count ~x:1 ()
  > let interior () = count ~y:2 ()
  > let dynamic x = count ?x ()
  > let explicit_undefined () = opt_undefined ~x:Js.undefined ()
  > let explicit_unit () = opt_unit ~x:() ()
  > let required () = required_undefined Js.undefined
  > let erased_before () = ignored_before 7 ()
  > let erased_after () = ignored_after 7 ()
  > let erased_effect () = ignored_before (tick 7) ()
  > let erased_unit () = unit_before () ()
  > let new_omitted () = construct ()
  > let send_omitted receiver = send receiver ()
  > EOF
  $ dune build @melange
  $ cat > check.cjs <<'EOF'
  > const assert = require("node:assert/strict");
  > let hits = [];
  > globalThis.auditCapture = function() { return Array.from(arguments); };
  > globalThis.auditUnit = () => { hits.push("unit"); return {MEL_PRIVATE_NESTED_SOME_NONE:0}; };
  > globalThis.auditVariant = () => { hits.push("variant"); return "A"; };
  > globalThis.auditOption = () => { hits.push("option"); return undefined; };
  > globalThis.auditCount = function() { return arguments.length; };
  > globalThis.auditTick = n => { hits.push(n); return n; };
  > globalThis.AuditCtor = function() { this.count = arguments.length; };
  > (async () => {
  >   for (const ext of ["js", "mjs"]) {
  >     const m = await import("./_build/default/out/input." + ext);
  >     for (const name of ["omitted", "none", "erased_before", "erased_after", "erased_unit"])
  >       assert.equal(m[name](), 0, name);
  >     for (const name of ["some", "explicit_undefined", "explicit_unit", "required"])
  >       assert.equal(m[name](), 1, name);
  >     assert.equal(m.interior(), 2);
  >     assert.equal(m.dynamic(undefined), 0);
  >     assert.equal(m.dynamic(7), 1);
  >     hits = [];
  >     assert.equal(m.erased_effect(), 0);
  >     assert.deepEqual(hits, [7]);
  >     assert.equal(m.new_omitted().count, 0);
  >     assert.equal(m.send_omitted({count: globalThis.auditCount}), 0);
  >     hits = [];
  >     assert.equal(m.effectful_unit(), 1);
  >     assert.deepEqual(hits, ["unit"]);
  >     assert.equal(m.generic_unit(), 1);
  >     assert.equal(m.dynamic_generic(undefined), 1);
  >     assert.equal(m.literal_unit_array(), 1);
  >     assert.equal(m.dynamic_unit_array([undefined]), 1);
  >     assert.equal(m.dynamic_unit_array([]), 0);
  >     const assignment = {};
  >     m.assign_optional(assignment, undefined);
  >     assert.equal(Object.hasOwn(assignment, "value"), true);
  >     assert.equal(assignment.value, undefined);
  >     m.assign_optional(assignment, 7);
  >     assert.equal(assignment.value, 7);
  >     const someUndefined = {MEL_PRIVATE_NESTED_SOME_NONE:0};
  >     for (const fn of [m.dynamic_unit, m.dynamic_undefined]) {
  >       assert.equal(fn(undefined), 0);
  >       assert.equal(fn(someUndefined), 1);
  >     }
  >     assert.deepEqual(m.dynamic_capture(undefined, undefined), []);
  >     assert.deepEqual(m.dynamic_capture(7, undefined), [7]);
  >     assert.deepEqual(m.dynamic_capture(undefined, 8), [undefined, 8]);
  >     assert.deepEqual(m.dynamic_capture(someUndefined, undefined), [undefined]);
  >     assert.deepEqual(m.nested_none(), [undefined]);
  >     assert.equal(m.inserted_constant(), 1);
  >     assert.equal(m.expanded_variant(), 2);
  >     assert.equal(m.dynamic_construct(undefined).count, 0);
  >     assert.equal(m.dynamic_construct(7).count, 1);
  >     const receiver = { count: function() { assert.equal(this, receiver); return arguments.length; } };
  >     assert.equal(m.dynamic_send(receiver, undefined), 0);
  >     assert.equal(m.dynamic_send(receiver, 7), 1);
  >     assert.deepEqual(m.dynamic_variant(undefined), []);
  >     assert.deepEqual(m.dynamic_variant("A"), ["alpha"]);
  >     hits = [];
  >     assert.deepEqual(m.effectful_variant(), ["alpha"]);
  >     assert.deepEqual(hits, ["variant"]);
  >     hits = [];
  >     const getter = {get count() { hits.push("getter"); return globalThis.auditCount; }};
  >     assert.equal(m.effectful_send(getter), 0);
  >     assert.deepEqual(hits, ["getter", "option"]);
  >     console.log(ext, "controls: ok");
  >   }
  > })().catch(e => { console.error(e); process.exitCode = 1; });
  > EOF
  $ node check.cjs
  js controls: ok
  mjs controls: ok

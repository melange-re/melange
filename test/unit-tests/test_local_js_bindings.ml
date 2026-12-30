open Melangelib

let bindings name code expected =
  ( name,
    `Quick,
    fun () ->
      let names = ref String.Set.empty in
      let on_binding name = names := String.Set.add name !names in
      ignore
        (Melange_ffi.Classify_function.classify_stmt ~loc:Location.none
           ~on_binding code);
      Alcotest.(check (list string)) name expected (String.Set.elements !names)
  )

let reset () =
  Lam_compile_env.register_local_js_binding "helper";
  let check = Alcotest.(check bool) in
  check "registered" true (Lam_compile_env.is_local_js_binding "helper");
  Lam_compile_env.reset ();
  check "next compilation" false (Lam_compile_env.is_local_js_binding "helper")

let suite =
  [
    bindings "declarations"
      {|function f(arg) { var inner; } class C { static { var inner; } }
        const arrow = x => x; var v; var v; let x;|}
      [ "C"; "arrow"; "f"; "v"; "x" ];
    bindings "patterns"
      {|const {key: alias, nested: {value}, shorthand, ...rest} = obj;
        let [first, , ...tail] = array; ({key: assigned} = obj);|}
      [ "alias"; "first"; "rest"; "shorthand"; "tail"; "value" ];
    bindings "hoisted var"
      {|if (true) { var a; let x; function hidden() {} }
        for (let x of []) { var b; } for (var i = 0; i < 1; i++) {}
        switch (0) { case 0: var c; let x; }
        try { var d; } catch (error) { var e; } finally { var f; }|}
      [ "a"; "b"; "c"; "d"; "e"; "f"; "i" ];
    bindings "imports"
      {|import x, {foo as y, z} from 'm'; import * as ns from 'n';|}
      [ "ns"; "x"; "y"; "z" ];
    bindings "references" "/* foo */ Math.abs(value);" [];
    ("reset", `Quick, reset);
  ]

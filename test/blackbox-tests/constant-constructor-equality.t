Comparing against a constant constructor or an unboxed option literal
shouldn't need Caml_obj (#2203).

  $ . ./setup.sh
  $ cat > dune-project << EOF
  > (lang dune 3.13)
  > (using melange 0.1)
  > EOF

  $ cat > dune << EOF
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange)
  >  (preprocess (pps melange.ppx)))
  > EOF

  $ cat > equal.ml <<'EOF'
  > type color = Red | Green | Blue of int
  > let is_empty xs = xs = []
  > let not_empty xs = xs <> []
  > let is_red c = c = Red
  > let not_green c = Green <> c
  > let is_ready tag = tag = `Ready
  > let is_ruby lang = lang = Some "ruby"
  > let not_ruby lang = Some "ruby" <> lang
  > let is_none x = x = None
  > let is_true x = x = Some true
  > let not_false x = Some false <> x
  > let is_empty_list x = x = Some []
  > let is_red_option x = x = Some Red
  > let is_ready_option x = Some `Ready = x
  > let red = ( = ) Red
  > let nonempty = ( <> ) ([] : int list)
  > let ruby = ( = ) (Some "ruby")
  > let ready = ( = ) (`Ready : [ `Ready | `Other of int ])
  > let yes = ( = ) (Some true)
  > EOF

Check both outcomes. Constructors with boxed payloads still need structural
equality, and comparing a function through Obj.repr must still raise.

  $ cat > run.ml <<'EOF'
  > open Equal
  > type flag = Off [@mel.as undefined] | On
  > let check f yes no = assert (f yes && not (f no))
  > let () =
  >   check is_empty [] [1];
  >   check not_empty [1] [];
  >   check is_red Red Green;
  >   check not_green Red Green;
  >   check is_ready `Ready (`Other 1);
  >   check is_ruby (Some "ruby") None;
  >   check not_ruby None (Some "ruby");
  >   check is_none None (Some "ruby");
  >   check is_true (Some true) (Some false);
  >   check not_false None (Some false);
  >   check is_empty_list (Some []) (Some [1]);
  >   check is_red_option (Some Red) (Some (Blue 1));
  >   check is_ready_option (Some `Ready) (Some (`Other 1));
  >   check red Red (Blue 1);
  >   check nonempty [1] [];
  >   check ruby (Some "ruby") None;
  >   check ready `Ready (`Other 1);
  >   check yes (Some true) (Some false);
  >   check (( = ) (Blue 1)) (Blue 1) (Blue 2);
  >   check (( = ) (Some None)) (Some None) None;
  >   check (fun o -> o = Some ()) (Some ()) None;
  >   check (fun o -> o = Some Off) (Some Off) (Some On);
  >   check (fun c -> c = Blue 1) (Blue 1) (Blue 2);
  >   check (fun o -> o = Some None) (Some None) None;
  >   check (fun o -> o <> Some [1]) (Some [2]) (Some [1]);
  >   (* Both strings decode to "a" in JavaScript. *)
  >   assert (Some {js|\u0061|js} = Some {js|a|js});
  >   assert (not (Some {js|\u0061|js} <> Some {js|a|js}))
  > let expect_invalid_argument f =
  >   match f () with
  >   | exception Invalid_argument _ -> ()
  >   | _ -> assert false
  > let () =
  >   let fn = Obj.repr Fun.id in
  >   let erased = ( = ) fn in
  >   expect_invalid_argument (fun () -> erased (Obj.repr Red));
  >   expect_invalid_argument (fun () -> fn = Obj.repr 0);
  >   expect_invalid_argument (fun () -> fn <> Obj.repr []);
  >   expect_invalid_argument (fun () -> fn = Obj.repr (Some "ruby"))
  > (* A user-defined Some can hide a function. *)
  > type packed = None | Some : 'a -> packed
  > let () =
  >   let fn = Some Fun.id in
  >   expect_invalid_argument (fun () -> fn = Some 1);
  >   expect_invalid_argument (fun () -> fn = Some Red);
  >   expect_invalid_argument (fun () -> fn <> Some "ruby")
  > EOF

  $ dune build @melange
  $ grep -E 'require|return' _build/default/out/equal.js
  const Caml_obj = require("melange.js/caml_obj.js");
    return xs === /* [] */ 0;
    return xs !== /* [] */ 0;
    return c === /* Red */ 0;
    return /* Green */ 1 !== c;
    return tag === "Ready";
    return lang === "ruby";
    return "ruby" !== lang;
    return x === undefined;
    return x === true;
    return false !== x;
    return x === /* [] */ 0;
    return x === /* Red */ 0;
    return "Ready" === x;
    return Caml_obj.caml_equal(/* Red */ 0, param);
    return Caml_obj.caml_notequal(/* [] */ 0, param);
    return Caml_obj.caml_equal(partial_arg, param);
    return Caml_obj.caml_equal("Ready", param);
    return Caml_obj.caml_equal(partial_arg$1, param);
  $ node _build/default/out/run.js

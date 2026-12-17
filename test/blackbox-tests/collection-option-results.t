Collection lookups must distinguish missing entries from present undefined values.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > let show = function
  >   | None -> "missing"
  >   | Some None -> "stored None"
  >   | Some (Some n) -> string_of_int n
  > let first a = Js.Array.at ~index:0 a
  > let take name f =
  >   let a = [|None|] in
  >   let stored = f a in
  >   let empty = f a in
  >   Js.log4 name (show stored) (show empty) (Array.length a)
  > let () =
  >   take "pop" Js.Array.pop;
  >   take "shift" Js.Array.shift;
  >   let a = [|None; Some 2|] in
  >   let last = Js.Array.at ~index:(-1) in
  >   Js.log4 "at" (show (first a)) (show (last a)) (show (last [||]));
  >   Js.log3 "bounds" (show (Js.Array.at ~index:2 a)) (show (Js.Array.at ~index:(-3) a));
  >   let find = Js.Array.find ~f:Option.is_none in
  >   Js.log3 "find" (show (find a)) (show (find [|Some 1|]));
  >   Js.log2 "findi" (show (Js.Array.findi ~f:(fun _ i -> i=0) a));
  >   Js.log2 "findLast" (show (Js.Array.findLast ~f:Option.is_none a));
  >   Js.log2 "findLasti" (show (Js.Array.findLasti ~f:(fun _ i -> i=0) a));
  >   let m = Js.Map.make () in
  >   let get = Js.Map.get ~key:"x" in
  >   ignore (Js.Map.set ~key:"x" ~value:None m);
  >   Js.log3 "map" (show (get m)) (show (Js.Map.get ~key:"absent" m));
  >   let w = Js.WeakMap.make () and key = Js.Dict.empty () in
  >   ignore (Js.WeakMap.set ~key ~value:None w);
  >   Js.log3 "weak" (show (Js.WeakMap.get ~key w)) (show (Js.WeakMap.get ~key:(Js.Dict.empty ()) w));
  >   ignore (Js.WeakMap.set ~key ~value:(Some 3) w);
  >   Js.log2 "weak value" (show (Js.WeakMap.get ~key w));
  >   let d = Js.Dict.fromList ["x",None] in
  >   Js.log3 "dict" (show (Js.Dict.get d "x")) (show (Js.Dict.get d "absent"));
  >   let units = Js.Map.fromArray [|"x", ()|] in
  >   Js.log3 "unit" (Option.is_some (Js.Map.get ~key:"x" units)) (Option.is_some (first [|()|]));
  >   Js.log2 "nested" (match first [|Some None|] with Some (Some None) -> true | _ -> false);
  >   let nested = Js.WeakMap.make () in
  >   ignore (Js.WeakMap.set ~key ~value:(Some None) nested);
  >   Js.log2 "nested weak" (match Js.WeakMap.get ~key nested with Some (Some None) -> true | _ -> false);
  >   Js.log2 "integer" (Js.Array.pop [|42|]);
  >   Js.log2 "null" (Js.Array.pop [|Js.null|]);
  >   let calls = ref 0 in
  >   let a = [|Some 4; Some 5|] in
  >   let found = Js.Array.find ~f:(fun _ -> incr calls; a.(0) <- Some 9; true) a in
  >   Js.log3 "before mutation" (show found) !calls;
  >   let hole () : int option array = [%mel.raw "new Array(1)"] in
  >   Js.log4 "holes" (show (first (hole ()))) (show (Js.Array.pop (hole ()))) (show (Js.Array.shift (hole ())));
  >   Js.log2 "find hole" (show (find (hole ())));
  >   let a = [|None|] in
  >   Js.log2 "deleted by predicate" (show (Js.Array.find ~f:(fun _ -> ignore (Js.Array.pop a); true) a))
  > EOF
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ dune build @melange
  $ node _build/default/out/input.js
  pop stored None missing 0
  shift stored None missing 0
  at stored None 2 missing
  bounds missing missing
  find stored None missing
  findi stored None
  findLast stored None
  findLasti stored None
  map stored None missing
  weak stored None missing
  weak value 3
  dict stored None missing
  unit true true
  nested true
  nested weak true
  integer 42
  null null
  before mutation 4 1
  holes missing missing missing
  find hole missing
  deleted by predicate stored None

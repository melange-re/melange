Check a stored None, an empty array and a hole. All three read as undefined in JS.

  $ . ./setup.sh
  $ cat > run.ml <<'EOF'
  > let show = function None -> "missing" | Some None -> "stored" | Some (Some n) -> string_of_int n
  > let check name f =
  >   Js.log4 name (show (f [|None|])) (show (f [||])) (show (f [%mel.raw "Array(1)"]))
  > let () =
  >   check "pop" Js.Array.pop;
  >   check "shift" Js.Array.shift;
  >   check "at" (Js.Array.at ~index:(-1));
  >   check "find" (Js.Array.find ~f:Option.is_none);
  >   check "findi" (Js.Array.findi ~f:(fun _ i -> i = 0));
  >   check "findLast" (Js.Array.findLast ~f:Option.is_none);
  >   check "findLasti" (Js.Array.findLasti ~f:(fun _ i -> i = 0));
  >   let a = [|None|] in
  >   let found = Js.Array.find ~f:(fun _ -> ignore (Js.Array.pop a); true) a in
  >   Js.log3 "deleted by predicate" (show found) (Array.length a);
  >   let a = [|Some 4|] in
  >   let found = Js.Array.find ~f:(fun _ -> a.(0) <- Some 9; true) a in
  >   Js.log2 "before mutation" (show found);
  >   let m = Js.Map.fromArray [|"x", None|] in
  >   let get = Js.Map.get ~key:"x" in
  >   Js.log3 "map" (show (get m)) (show (get (Js.Map.make ())));
  >   let w = Js.WeakMap.make () and key = Js.Dict.empty () in
  >   ignore (Js.WeakMap.set ~key ~value:None w);
  >   Js.log3 "weak" (show (Js.WeakMap.get ~key w)) (show (Js.WeakMap.get ~key:(Js.Dict.empty ()) w));
  >   let nested = Js.WeakMap.make () in
  >   ignore (Js.WeakMap.set ~key ~value:(Some None) nested);
  >   Js.log2 "nested" (Js.WeakMap.get ~key nested = Some (Some None));
  >   Js.log2 "unit" (Option.is_some (Js.Array.at ~index:0 [|()|]))
  > EOF
  $ printf '%s\n' '(lang dune 3.9)' '(using melange 0.1)' > dune-project
  $ echo '(melange.emit (target out) (libraries melange) (preprocess (pps melange.ppx)))' > dune
  $ dune build @melange
  $ node _build/default/out/run.js
  pop missing missing missing
  shift missing missing missing
  at missing missing missing
  find missing missing missing
  findi missing missing missing
  findLast missing missing missing
  findLasti missing missing missing
  deleted by predicate missing 0
  before mutation 4
  map missing missing
  weak missing missing
  nested false
  unit false

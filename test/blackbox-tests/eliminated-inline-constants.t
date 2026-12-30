A dropped match arm or exception handler must not load Crash. Inline
and ordinary references should both print 0, with no startup exception.

  $ . ./setup.sh
  $ cat > crash.ml <<'ML'
  > let () = failwith "unexpected startup"
  > let ordinary = 1
  > let n = 1 [@@mel.inline]
  > ML
  $ melc -ppx melppx -o crash.js crash.ml
  $ cat > check.js <<'JS'
  > try { console.log(require("./run.js").result) }
  > catch (e) { console.log(e._1) }
  > JS
  $ for field in ordinary n; do
  >   echo "let f = function _ -> 0 | _ -> Crash.$field" > run.ml
  >   echo 'let result = f 1' >> run.ml
  >   melc -w -11 -I . -o run.js run.ml && node check.js
  >   echo "let f g = try g () with _ -> 0 | _ -> Crash.$field" > run.ml
  >   echo 'let result = f (fun () -> raise Not_found)' >> run.ml
  >   melc -w -11 -I . -o run.js run.ml && node check.js
  > done
  0
  0
  unexpected startup
  unexpected startup

A reachable use of the same inline constant still requires the import.

  $ echo 'let result = Crash.n' > run.ml
  $ melc -I . -o run.js run.ml && node check.js
  unexpected startup

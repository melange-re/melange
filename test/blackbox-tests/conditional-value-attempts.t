A let in one branch forces statements. Doubling the nesting depth should
cost less than 4x the allocated words, even with a wrapped closure.

  $ . ./setup.sh
  $ allocations () {
  >   call=x
  >   fn=x
  >   for i in $(seq "$1"); do
  >     call="succ (if c then $call else let y = x + 1 in y + y)"
  >     f="Sys.opaque_identity (fun [@u] x -> succ ($fn))"
  >     fn="(if c then $f else let y = x + 1 in fun [@u] x -> y + x) x [@u]"
  >   done
  >   echo "let run c x = $call, $fn" > run.ml
  >   echo 'let () = Js.log (run true 1, run false 1)' >> run.ml
  >   OCAMLRUNPARAM=v=0x400 melc -ppx melppx -o run.js run.ml 2>stats || return 1
  >   awk '/^allocated_words:/ {n=$2} END {print n}' stats
  > }
  $ small=$(allocations 7)
  $ large=$(allocations 14)
  $ test "$large" -lt "$((4 * small))"
  [1]
  $ node run.js
  [ [ 15, 15 ], [ 5, 3 ] ]

A raw declaration cannot go inside a ternary.

  $ cat > raw.ml <<'ML'
  > let f c =
  >   succ (if c then
  >           let module _ = struct [%%mel.raw "const x = 1; console.log(x);"] end in 2
  >         else 3)
  > let () = Js.log (f true, f false)
  > ML
  $ melc -ppx melppx -o raw.js raw.ml
  $ node -e 'try { require("./raw.js") } catch (e) { console.log(e.name) }'
  SyntaxError

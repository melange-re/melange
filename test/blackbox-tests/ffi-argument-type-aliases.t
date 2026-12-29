The PPX needs the argument types to spread an array or build an object.

  $ . ./setup.sh
  $ cat > variadic.ml <<'ML'
  > type join = string -> string array -> string
  > external join : join = "join" [@@mel.module "node:path"] [@@mel.variadic]
  > let call () = join "a" [|"b"|]
  > let load () = Js.import join
  > ML
  $ melc -alert -unprocessed -ppx melppx -c variadic.ml
  File "variadic.ml", line 2, characters 0-73:
  2 | external join : join = "join" [@@mel.module "node:path"] [@@mel.variadic]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@mel.variadic]' requires an explicit array argument
  [2]
  $ cat > factory.ml <<'ML'
  > type options
  > type make = name:string -> options
  > external make : make = "" [@@mel.obj]
  > let create = make
  > let options = make ~name:"a"
  > ML
  $ melc -ppx melppx -c factory.ml
  File "factory.ml", line 3, characters 0-37:
  3 | external make : make = "" [@@mel.obj]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@@mel.obj]' requires explicit argument types for a function-valued external
  [2]

An empty object is still a valid value, and explicit arguments work.

  $ cat > valid.ml <<'ML'
  > type options
  > external empty : options = "" [@@mel.obj]
  > external make : name:string -> options = "" [@@mel.obj]
  > external join : string -> string array -> string = "join" [@@mel.module "node:path"] [@@mel.variadic]
  > let () = Js.log (empty, make ~name:"a", join "a" [|".."; "b"|])
  > ML
  $ melc -ppx melppx -o valid.js valid.ml && node valid.js
  [ {}, { name: 'a' }, 'b' ]

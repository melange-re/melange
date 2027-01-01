Array.of distinguishes one undefined argument from no arguments. All of
these applications use the same unary callback.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > type 'a maker = ('a -> 'a array [@u])
  > external singleton : unit maker = "of" [@@mel.scope "Array"]
  > let variable (u : unit) = singleton u [@u]
  > let local () = let u = () in singleton u [@u]
  > let annotated () = singleton (() : unit) [@u]
  > let opaque () = singleton (Sys.opaque_identity ()) [@u]
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function local(/,/^}/p; /^function opaque(/,/^}/p' run.js
  function local(param) {
    return Array.of(undefined);
  }
  function opaque(param) {
    return Array.of(undefined);
  }
  $ node <<'JS'
  > const m = require("./run.js");
  > console.log(m.variable(undefined), m.local(), m.annotated(), m.opaque());
  > JS
  [ undefined ] [ undefined ] [ undefined ] [ undefined ]

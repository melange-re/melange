A labelled unit argument occupies one slot, whether it is a variable or
a literal.

  $ . ./setup.sh
  $ cat > run.ml <<'ML'
  > type maker = (value:unit -> unit array [@u])
  > external singleton : maker = "of" [@@mel.scope "Array"]
  > let variable (u : unit) = singleton ~value:u [@u]
  > let literal () = singleton ~value:() [@u]
  > ML
  $ melc -ppx melppx -o run.js run.ml
  $ sed -n '/^function literal(/,/^}/p' run.js
  function literal(param) {
    return Array.of(undefined);
  }
  $ node -e 'const m = require("./run.js"); console.log(m.variable(undefined), m.literal())'
  [ undefined ] [ undefined ]

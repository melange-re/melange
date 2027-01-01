Lifting an effect out of the callee must preserve both the effect and
the unbound function value returned by the sequence.

  $ . ./setup.sh
  $ cat > lib.ml <<'ML'
  > type fn = (int -> string [@u])
  > external to_string : fn = "Object.prototype.toString"
  > let f = to_string
  > ML
  $ melc -ppx melppx -o lib.js lib.ml
  $ cat > run.ml <<'ML'
  > let seen = ref 0
  > let[@inline never] call (f : Lib.fn) = f 1 [@u]
  > let control b = call (if b then incr seen; Lib.f)
  > let direct b = (if b then incr seen; Lib.f) 1 [@u]
  > ML
  $ melc -ppx melppx -I . -o run.js run.ml
  $ sed -n '/^function direct(/,/^}/p' run.js
  function direct(b) {
    if (b) {
      seen.contents = seen.contents + 1 | 0;
    }
    return Lib.f(1);
  }
  $ node <<'JS'
  > const m = require("./run.js");
  > console.log(m.control(true), m.direct(true), m.seen.contents);
  > JS
  [object Undefined] [object Object] 2

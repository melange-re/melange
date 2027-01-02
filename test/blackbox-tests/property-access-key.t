Out-of-range integer-like property names are accessed as strings

The key is `min_int` with a trailing zero on 64-bit hosts.

  $ . ./setup.sh
  $ cat > x.ml <<'EOF'
  > type t
  > external get : t -> int = "-46116860184273879040" [@@mel.get]
  > let get_property x = get x
  > EOF
  $ melc -ppx melppx x.ml -o x.js
  $ node <<'EOF'
  > const { get_property } = require("./x.js");
  > const key = "-46116860184273879040";
  > console.log(get_property({ [key]: 42 }));
  > EOF
  42

Adjacent integer keys can fit an OCaml int but round to the same JavaScript number.

  $ cat > keys.ml <<'EOF'
  > type t = { a : int [@mel.as "9007199254740992"]; mutable b : int [@mel.as "9007199254740993"] }
  > let r = Sys.opaque_identity { a = 1; b = 2 }
  > let () = Js.log (r.a, r.b); r.b <- 3; Js.log (r.a, r.b)
  > EOF
  $ melc -o keys.js keys.ml && node keys.js
  [ 1, 2 ]
  [ 1, 3 ]

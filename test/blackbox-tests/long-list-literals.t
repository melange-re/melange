Long constant and computed lists must load without overflowing the JS parser.
Keep the order of calls and the original tail of an open list.

  $ . ./setup.sh
  $ node <<'JS' > run.ml
  > const xs = Array.from({length: 2000}, (_, i) => i);
  > console.log("let all = [" + xs.join(";") + "]");
  > console.log('external mark : int -> int = "mark"');
  > console.log("let build tail = " + xs.map(i => "mark " + i + " :: ").join("") + "tail");
  > JS
  $ melc -ppx melppx -o run.js run.ml
  $ node --stack-size=512 <<'JS'
  > let m;
  > try { m = require("./run.js"); }
  > catch (e) { console.log(e.name); process.exit(0); }
  > let next = 0;
  > global.mark = i => { if (i !== next++) throw Error("order"); return i; };
  > function check(xs, tail) {
  >   for (let i = 0; i < 2000; ++i, xs = xs.tl)
  >     if (xs.hd !== i) throw Error("head");
  >   console.log(xs === tail);
  > }
  > check(m.all, 0);
  > check(m.build(m.all), m.all);
  > console.log(next);
  > JS
  RangeError

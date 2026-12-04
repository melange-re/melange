Exported functions cannot assume that a callback has stable JS arity.
Keep dynamic dispatch in loops, loop bounds, recursion and nested calls.

  $ . ./setup.sh
  $ cat > main.ml <<'EOF'
  > let fold f init xs =
  >   let r = ref init in
  >   for i = 0 to Array.length xs - 1 do
  >     r := f !r xs.(i)
  >   done;
  >   !r
  > let once f =
  >   for _ = f 0 0 to 0 do
  >     ()
  >   done
  > let rec fold_rec f acc = function
  >   | [] -> acc
  >   | x :: xs -> fold_rec f (f acc x) xs
  > let rec retry f = if f 0 0 then () else retry f
  > let twice f x = f (f x 1) 2
  > let existsi p s =
  >   let n = String.length s in
  >   let rec loop i = if i = n then false else p i s.[i] || loop (i + 1) in
  >   loop 0
  > let rec fold_right f xs acc =
  >   match xs with [] -> acc | x :: rest -> f x (fold_right f rest acc)
  > let rec pick f g xs =
  >   match xs with
  >   | [] -> 0
  >   | [ x ] -> f x 0
  >   | x :: y :: rest -> if g x y then f y 1 else pick f g rest
  > let each f n =
  >   for i = 1 to n do
  >     f i 1 2 3 4 5 6 7 8
  >   done
  > EOF

  $ melc main.ml > generated.js
  $ grep -E '^function |Curry\.|while \(true\)' generated.js
  function fold(f, init, xs) {
      r = Curry._2(f, r, Caml_array.get(xs, i));
  function once(f) {
    for (let _for = Curry._2(f, 0, 0); _for <= 0; ++_for) {
  function fold_rec(f, _acc, _param) {
    while (true) {
      _acc = Curry._2(f, acc, param.hd);
  function retry(f) {
    while (true) {
      if (Curry._2(f, 0, 0)) {
  function twice(f, x) {
    return Curry._2(f, Curry._2(f, x, 1), 2);
  function existsi(p, s) {
    while (true) {
      if (Curry._2(p, i, Caml_string.get(s, i))) {
  function fold_right(f, xs, acc) {
      return Curry._2(f, xs.hd, fold_right(f, xs.tl, acc));
  function pick(f, g, _xs) {
    while (true) {
        return Curry._2(f, x, 0);
      if (Curry._2(g, x, y)) {
        return Curry._2(f, y, 1);
  function each(f, n) {
      Curry.app(f, [

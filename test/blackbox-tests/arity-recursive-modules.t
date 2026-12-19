The polymorphic result keeps type-based arity inference out of this test.
Only the unary fields share their arity with the uninitialized placeholder.

  $ . ./setup.sh
  $ cat > dynamic.ml <<'EOF'
  > module rec P : sig
  >   module T : sig val f : 'a -> 'a end
  >   val g : int -> int -> int
  >   val h : 'a -> 'a
  > end = struct
  >   module T = struct let f x = P.h x end
  >   let g x y = x + y
  >   let h x = x
  > end
  > let use x n = P.T.f x, P.h x, P.g n 2
  > EOF
  $ melc dynamic.ml > dynamic.js
  $ sed -n '/^function use/,/^}/p' dynamic.js
  function use(x, n) {
    return [
      P.T.f(x),
      P.h(x),
      Curry._2(P.g, n, 2)
    ];
  }

Higher-arity calls stay conservative in mutually recursive modules and
when the module body has effects.

  $ cat > static.ml <<'EOF'
  > module rec A : sig val f : int -> int -> int end = struct
  >   let f x y = if x = 0 then y else B.g (x - 1) y
  > end
  > and B : sig val g : int -> int -> int end = struct
  >   let g x y = A.f x (y + 1)
  > end
  > let use x y = A.f x y
  > EOF
  $ melc static.ml > static.js
  $ sed -n '/^function use/,/^}/p' static.js
  function use(x, y) {
    return Curry._2(A.f, x, y);
  }

  $ cat > effect.ml <<'EOF'
  > module rec M : sig val f : int -> int -> int end = struct
  >   let _ = print_endline "init"
  >   let f x y = if x = 0 then y else M.f (x - 1) y
  > end
  > let use x y = M.f x y
  > EOF
  $ melc effect.ml > effect.js
  $ sed -n '/^function use/,/^}/p' effect.js
  function use(x, y) {
    return Curry._2(M.f, x, y);
  }

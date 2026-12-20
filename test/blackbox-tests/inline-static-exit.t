Inlining one arm of an or-pattern must leave the other copies' handlers intact.

  $ . ./setup.sh
  $ cat > input.ml <<'ML'
  > let[@inline never] big s = s ^ "!" ^ s
  > let[@inline always] pick x y flag =
  >   match x, y with
  >   | (0, _) | (_, 0) -> if flag then "t" else big "a" ^ big "b"
  >   | _ -> "other"
  > let constant = pick 0 5 true
  > let computed = pick (Sys.opaque_identity 0) 5 (Sys.opaque_identity false)
  > module Make (X : sig val flag : bool end) = struct
  >   let pick x y =
  >     match x, y with
  >     | (0, _) | (_, 0) -> if X.flag then "t" else big "a" ^ big "b"
  >     | _ -> "other"
  > end
  > module A = Make(struct let flag = true end)
  > module B = Make(struct let flag = false end)
  > let[@inline always] nested x y z w flag =
  >   match x, y with
  >   | (0, _) | (_, 0) ->
  >     (match z, w with
  >      | (0, _) | (_, 0) -> if flag then "t" else big "a" ^ big "b"
  >      | _ -> "inner")
  >   | _ -> "outer"
  > let nested_constant = nested 0 5 0 5 true
  > let[@inline always] guarded x y flag =
  >   match x, y with
  >   | (0, v) | (v, 5) when flag -> big (string_of_int v)
  >   | (0, _) | (_, 0) -> "zero"
  >   | _ -> "other"
  > let bound_constant = guarded 0 5 true
  > external get : int -> int = "get"
  > let[@inline always] safe x flag =
  >   match get x with
  >   | exception _ -> "raised"
  >   | _ -> if flag then "t" else big "a" ^ big "b"
  > let safe_constant = safe 0 true
  > ML
  $ cat > cross_lib.ml <<'ML'
  > let[@inline always] pick x y flag =
  >   match x, y with
  >   | (0, _) | (_, 0) ->
  >     if flag then "t" else "a" ^ string_of_int x ^ string_of_int (x + y)
  >   | _ -> "other"
  > module Make (X : sig val x : int val y : int val flag : bool end) = struct
  >   let result = pick X.x X.y X.flag
  > end
  > ML
  $ cat > cross_client.ml <<'ML'
  > let constant = Cross_lib.pick 0 5 true
  > let both x y flag =
  >   Cross_lib.pick x y true ^ " " ^ Cross_lib.pick x y flag
  > module A = Cross_lib.Make(struct let x = 0 let y = 5 let flag = true end)
  > module B = Cross_lib.Make(struct let x = Sys.opaque_identity 0 let y = 5 let flag = false end)
  > ML
  $ melc -ppx melppx -o input.js input.ml
  $ melc --mel-cross-module-opt -c -o cross_lib.cmj cross_lib.ml
  $ melc --mel-cross-module-opt -I . -o cross_client.js cross_client.ml
  $ node <<'JS'
  > global.get = x => { if (x === 7) throw new Error(); return x };
  > const m = require('./input.js');
  > console.log(m.constant, m.computed);
  > for (const [x, y] of [[0, 5], [5, 0], [5, 5]]) {
  >   console.log(m.pick(x, y, false), m.Make({flag: false}).pick(x, y), m.A.pick(x, y), m.B.pick(x, y));
  > }
  > console.log('nested', m.nested_constant, m.nested(0, 5, 0, 5, false),
  >   m.nested(3, 0, 3, 4, true), m.nested(3, 4, 0, 0, true));
  > console.log('guard', m.bound_constant, m.guarded(0,5,false), m.guarded(3,5,true), m.guarded(3,4,true));
  > console.log('exception', m.safe_constant, m.safe(1,false), m.safe(7,false));
  > const c = require('./cross_client.js');
  > console.log('cross', c.constant, c.both(0,5,false), c.both(1,5,false), c.A.result, c.B.result);
  > JS
  t a!ab!b
  a!ab!b a!ab!b t a!ab!b
  a!ab!b a!ab!b t a!ab!b
  other other other other
  nested t a!ab!b inner outer
  guard 5!5 zero 3!3 other
  exception t a!ab!b raised
  cross t t a05 other other t a05

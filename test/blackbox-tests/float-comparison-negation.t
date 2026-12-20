All four negated comparisons must be true when either operand is NaN.
Check both typed comparisons and the corresponding JavaScript primitives.

  $ . ./setup.sh
  $ cat > input.ml <<'ML'
  > external lt : float -> float -> bool = "#unsafe_lt"
  > external le : float -> float -> bool = "#unsafe_le"
  > external gt : float -> float -> bool = "#unsafe_gt"
  > external ge : float -> float -> bool = "#unsafe_ge"
  > let typed (x : float) y =
  >   [| not (x < y); not (x <= y); not (x > y); not (x >= y) |]
  > let ffi x y =
  >   [| not (lt x y); not (le x y); not (gt x y); not (ge x y) |]
  > let double_negation (x : float) y = not (not (x < y))
  > let branch (x : float) y = if x < y then 0 else 1
  > let integer (x : int) y = not (x < y)
  > let effects = ref 0
  > let operand (x : float) = incr effects; x
  > let effectful x y = not (operand x < operand y)
  > ML
  $ melc input.ml -o input.js
  $ node <<'JS'
  > const assert = require('node:assert/strict');
  > const t = require('./input.js');
  > const values = [NaN, -Infinity, -1, -0, 0, 1, Infinity];
  > let mismatches = 0;
  > for (const x of values) for (const y of values) {
  >   const expected = [!(x < y), !(x <= y), !(x > y), !(x >= y)];
  >   const actual = t.typed(x, y);
  >   assert.deepEqual(t.ffi(x, y), actual);
  >   if (expected.some((v, i) => v !== actual[i])) ++mismatches;
  >   assert.equal(t.double_negation(x, y), x < y);
  >   assert.equal(t.branch(x, y), x < y ? 0 : 1);
  > }
  > console.log('mismatches', mismatches);
  > console.log('NaN', ...t.typed(NaN, 0));
  > console.log('integer', t.integer(1, 2), t.integer(2, 1));
  > console.log('effectful', t.effectful(NaN, 0), t.effects.contents);
  > JS
  mismatches 13
  NaN false false false false
  integer false true
  effectful false 2

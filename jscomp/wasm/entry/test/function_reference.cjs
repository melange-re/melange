"use strict";
const assert = require("node:assert/strict");
const { join } = require("node:path");
const effectsRoot = process.argv[2];
const prefixRoot = process.argv[3];
const overRoot = process.argv[4];
assert.ok(effectsRoot && prefixRoot && overRoot,
  "pass the ordinary JavaScript output directories for effects, prefixes, and overapplication");
const effects = require(join(effectsRoot, "function_effects.js"));
const prefix = require(join(prefixRoot, "function_prefix.js"));
const over = require(join(overRoot, "function_over.js"));
const observed = {
  effects: [effects.direct1_check, effects.direct2_check, effects.direct16_check,
    effects.partial_check, effects.over_check, effects.nested_check, effects.unit_check,
    effects.staged_control_check, effects.staged_residual_check,
    effects.activation_direct, effects.activation_partial, effects.activation_over],
  prefixes: Array.from({length:15}, (_, index) => prefix[`prefix${String(index + 1).padStart(2, "0")}`]),
  over: [over.over_one, over.over_two, over.over_three, over.over_result_alias,
    Number(over.over_arity2_alias_identity), over.over_arity2_result, over.over_arity2_more],
};
assert.deepEqual(observed, {
  effects: [21, 2122, 136, 2122, 212223, 6, 42, 16, 26, 10, 10, 10],
  prefixes: Array.from({length:15}, () => 136),
  over: [1020304, 1020304, 1020304, 1020304, 1, 1000010, 1000010],
});
console.log(JSON.stringify(observed));

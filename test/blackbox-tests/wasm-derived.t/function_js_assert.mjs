import {createRequire} from "node:module";
import path from "node:path";
import assert from "node:assert/strict";
if (process.argv.length !== 4) throw new Error("use: function_js_assert.mjs JS_DIR node|bun");
const dir = path.resolve(process.argv[2]);
if (process.argv[3] === "bun") {
  assert.ok(process.versions.bun, "Bun was explicitly requested but Node executed");
} else if (process.argv[3] !== "node") {
  throw new Error("unknown JS runtime label");
}
const require = createRequire(import.meta.url);
const Z = require(path.resolve(dir, "Z_function_provider.js"));
const A = require(path.resolve(dir, "A_function_consumer.js"));
const observation_names = [
  "direct_unit", "direct_unary", "direct_binary", "imported_binary_partial",
  "imported_f16_prefix", "tuple_unary", "tuple_binary", "record_result",
  "list_result", "nested_result", "shared_alias_identity", "recursive_result",
  "mutual_even", "mutual_odd", "shared_nested_result", "rethrow_result",
  "imported_multilevel_result", "imported_isolated_stage_result", "imported_const_value",
];
assert.deepEqual(observation_names.map(name => A[name]),
  [40,5,304,506,136,8,708,708,10,6,1,5,11,111,1320,11,15,23,7]);
assert.strictEqual(Z.isolated_stage_result, 23);
const results = [
  Z.tuple_functions[1](3, 4),
  Z.record_function.call(3, 4),
  Z.function_list.hd(4),
  Z.make_nested(0)(2)(3),
];
const pending = Z.make_recursive(0);
const c = pending(2);
const pair = Z.make_mutual(1);
const mutual_values = [pair[0](2), pair[1](2)];
const shared_stage = Z.isolated_stage_pending_alias;
const stage_values = [shared_stage(3), shared_stage(3)];
assert.deepEqual(results, [304,304,5,5]);
assert.deepEqual(mutual_values, [12,123]);
assert.strictEqual(Z.multilevel_pending_alias(7), 15);
assert.deepEqual(stage_values, [26,29]);
console.log(JSON.stringify({kind:"unchanged-js-multi-unit",results,
  pending_result:pending(2), captured_after_two_calls:c,
  mutual_values, stage_values, ...A}));

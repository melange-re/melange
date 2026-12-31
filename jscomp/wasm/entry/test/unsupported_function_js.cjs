"use strict";
const assert = require("node:assert/strict");
const prefix = process.argv[2];
assert.ok(prefix?.startsWith("/") && prefix.endsWith("/unsupported_arity17.js"),
  "pass absolute ordinary-output prefix: .../unsupported_arity17.js");
const cases = [
  ["unsupported_arity17", m => assert.equal(m.result, 153)],
  ["unsupported_total17_alias", m => assert.equal(m.result, 153)],
  ["unsupported_consumer17", m => assert.equal(m.result, 153)],
  ["unsupported_provider17", m => assert.equal(m.provider17(...Array.from({length:17}, (_, index) => index)), 136)],
  // A fabricated opaque value has no sound JS or Wasm closure semantics.
  // Only verify the ordinary-output load; never provide a global substitute.
  ["unsupported_opaque_apply", m => assert.equal(typeof m.apply_opaque, "function")],
  ["unsupported_unknown_apply", m => assert.equal(typeof m.apply_unknown, "function")],
  ["unsupported_optional", m => assert.deepEqual({result:m.result,supplied:m.supplied}, {result:104,supplied:304})],
  ["unsupported_labelled", m => assert.deepEqual({result:m.result,completed:m.completed}, {result:304,completed:506})],
];
for (const [stem, check] of cases) {
  const m = require(prefix.replace("unsupported_arity17.js", `${stem}.js`));
  check(m);
  console.log(`${stem}=JS-LOAD-AND-ASSERTIONS-OK`);
}

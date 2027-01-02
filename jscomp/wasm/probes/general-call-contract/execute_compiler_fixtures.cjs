/* Execute unchanged native-Melange fixture output, not Wasm lowering. */
const assert = require("node:assert/strict");
const path = require("node:path");

const files = process.argv.slice(2);
assert.equal(files.length, 3, "usage: node|bun execute_compiler_fixtures.cjs arity17.js ordinary_calls.js source_default.js");
const [arity, ordinary, defaults] = files.map((name) => require(path.resolve(name)));
let checks = 0;
function equal(actual, expected, description) {
  assert.equal(actual, expected, description);
  checks++;
}

equal(arity.result, 153, "arity17 direct");
equal(arity.observed, 153, "arity17 observation");
equal(ordinary.direct, 6, "ordinary direct");
equal(ordinary.overapplied, 4, "curried overapplication");
equal(ordinary.returned(37), 37, "returned callable");
equal(ordinary.label_forward, 6, "labelled forward");
equal(ordinary.label_reverse, 8, "labelled reverse");
equal(ordinary.label_default_free_stage, 15, "labelled staged completion");
for (const input of [0, 1, 2, 17, 64]) {
  equal(ordinary.recurse(input), input, `recursion ${input}`);
}
equal(ordinary.capture_first, 6, "shared mutable capture first");
equal(ordinary.capture_second, 10, "shared mutable capture second");
const cell = { contents: 0 };
ordinary.write_mutable(cell);
equal(cell.contents, 17, "mutable argument");
const closure = ordinary.return_closure(10);
equal(closure(3), 13, "returned capture first");
equal(closure(4), 17, "returned capture second");
equal(ordinary.zero(), 17, "source unit call");
equal(ordinary.identity, 4, "source-stage overapplication");
equal(ordinary.late_result(37), 37, "final curried argument");
equal(defaults.present, 16, "explicit optional present");
equal(defaults.omitted, 20, "omitted default");
equal(defaults.capture_omitted, 21, "capture-dependent omitted default");
equal(defaults.capture_present, 16, "capture-dependent present default");
equal(defaults.defaults.contents, 1, "one omitted and one present call evaluate one default");
equal(defaults.capture.contents, 10, "default did not overwrite capture");
equal(defaults.absent_value, 17, "explicit absent option");
equal(defaults.absent_omitted, 17, "omitted option");
equal(defaults.absent_supplied, 18, "present option");
equal(typeof defaults.label_waiting, "function", "missing label remains callable");
equal(defaults.label_completed, 17, "unerasable optional completed by later label");
equal(defaults.label_omitted, 8, "absent labelled option");
equal(defaults.label_delivered, 18, "present labelled option");
equal(defaults.label_call, 17, "staged delivered labelled option");
equal(defaults.optional_default(3, undefined, 5), 20, "second omitted default");
equal(defaults.defaults.contents, 1, "default without capture side effect");
equal(defaults.capture_default(3, undefined, 5), 21, "third default evaluation");
equal(defaults.defaults.contents, 2, "two omitted captured defaults in total");
equal(defaults.capture_default(3, 8, 5), 16, "fourth call present default not evaluated");
equal(defaults.defaults.contents, 2, "present default remains unevaluated");

assert.equal(checks, 41, "unexpected native JS coverage count");
const runtime = typeof Bun === "undefined" ? `node ${process.version}` : `bun ${Bun.version}`;
console.log(`native-melange-engine=${runtime} checks=${checks} failures=0 wasm_support=false`);

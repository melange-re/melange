/* Execute the emitted core-Wasm fixture; do not model or lower OCaml here. */
const assert = require("node:assert/strict");
const fs = require("node:fs");

const filename = process.argv[2];
assert.ok(filename, "usage: node|bun execute_core_calls.cjs input.wasm");
const bytes = fs.readFileSync(filename);
assert.equal(WebAssembly.validate(bytes), true, "native WebAssembly validation");
assert.deepEqual(WebAssembly.Module.imports(new WebAssembly.Module(bytes)), []);

const exportNames = [
  "full_17", "uncurried_17", "partial_16", "resume_1", "curried_3",
  "curried_resume", "overapply", "capture_twice", "recurse_input", "recurse",
  "branch_low", "branch_high", "zero", "unit", "default_absent", "default_present",
  "label_rewrite", "label_staged", "default_staged_absent", "optional_absent",
  "optional_present", "wrong_count", "wrong_stage",
  "wrong_width", "wrong_continuation", "wrong_mutation",
];

async function instantiate() {
  // Use a fresh immutable input copy for each instance. Globals therefore test
  // independent closure/root extents, never accidental cross-instance sharing.
  const copy = new Uint8Array(bytes);
  assert.equal(WebAssembly.validate(copy), true, "native WebAssembly validation per instance");
  const { instance } = await WebAssembly.instantiate(copy);
  assert.deepEqual(Object.keys(instance.exports).sort(), exportNames.slice().sort());
  return instance.exports;
}

let checks = 1;
function result(exports, name, args, expected) {
  const actual = exports[name](...args);
  assert.equal(actual, expected, name);
  checks += 1;
  console.log(`RESULT ${name}(${args.join(",")}) = ${actual}`);
}

async function trap(name) {
  const exports = await instantiate();
  assert.throws(() => exports[name](), WebAssembly.RuntimeError, name);
  checks += 1;
  console.log(`TRAP ${name}`);
}

(async () => {
  const exports = await instantiate();
  const sixteen = Array.from({ length: 16 }, (_, index) => index + 1);
  const seventeen = [...sixteen, 17];
  result(exports, "full_17", [], 153);
  result(exports, "uncurried_17", seventeen, 153);
  result(exports, "partial_16", sixteen, 16);
  result(exports, "resume_1", [17], 153);
  result(exports, "resume_1", [17], 153);
  result(exports, "curried_3", [1, 2, 3], 6);
  result(exports, "curried_resume", [4], 10);
  result(exports, "curried_resume", [4], 10);
  result(exports, "overapply", [1, 2, 3, 4], 10);
  result(exports, "capture_twice", [], 7017);
  for (const input of [0, 1, 2, 17, 64]) {
    result(exports, "recurse_input", [input], input);
  }
  result(exports, "recurse", [], 17);
  result(exports, "branch_low", [], 5);
  result(exports, "branch_high", [], 7);
  result(exports, "zero", [], 0);
  result(exports, "unit", [], 17);
  result(exports, "default_absent", [], 20);
  result(exports, "default_present", [], 16);
  result(exports, "label_rewrite", [], 512);
  result(exports, "label_staged", [], 17);
  result(exports, "default_staged_absent", [], 20);
  result(exports, "optional_absent", [], 17);
  result(exports, "optional_present", [], 5);

  for (const name of [
    "wrong_count", "wrong_stage", "wrong_width", "wrong_continuation", "wrong_mutation",
  ]) {
    await trap(name);
  }
  assert.equal(checks, 33, "unexpected core-Wasm coverage count");
  const runtime = typeof Bun === "undefined" ? `node ${process.version}` : `bun ${Bun.version}`;
  console.log(`core-wasm-engine=${runtime} checks=${checks} failures=0`);
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});

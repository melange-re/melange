import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const module_ = await WebAssembly.compile(readFileSync(process.argv[2]));
const unit = await WebAssembly.instantiate(module_, {});
let first;
let second;
try {
  unit.exports.main();
  assert.fail("raising initializer unexpectedly returned success");
} catch (error) {
  first = error;
}
assert.ok(first instanceof WebAssembly.Exception, "first failure stays a native ML exception");
assert.equal(first.is(unit.exports.ocaml_exception), true, "canonical producer tag");
try {
  unit.exports.main();
  assert.fail("failed initializer returned a root on retry");
} catch (error) {
  second = error;
}
assert.ok(second, "retry cannot report a successful initialized root");
assert.equal(second.constructor.name, "RuntimeError", "retry observes the poisoned initialization state, not a fresh success");
console.log("INITIALIZATION-FAIL-CLOSED", first.constructor.name, second.constructor.name);

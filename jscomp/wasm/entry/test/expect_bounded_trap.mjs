import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const [path, unitName] = process.argv.slice(2);
const bytes = readFileSync(path);
assert.equal(WebAssembly.validate(bytes), true);
const module_ = await WebAssembly.compile(bytes);
const unit = await WebAssembly.instantiate(module_, {});
assert.throws(() => unit.exports.main(), error => {
  assert.equal(error instanceof WebAssembly.RuntimeError, true);
  return true;
}, `${unitName}: native trap must bypass the source's wildcard OCaml handler`);
console.log(`BOUNDED-TRAP-NOT-OCAML-EH ${unitName}`);

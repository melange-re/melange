import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const [path, ...expectedArgs] = process.argv.slice(2);
const expected = expectedArgs.map(value => value === "_" ? null : Number(value));
const bytes = readFileSync(path);
assert.equal(WebAssembly.validate(bytes), true);
const module_ = await WebAssembly.compile(bytes);
const unit = await WebAssembly.instantiate(module_, {});
const root = unit.exports.main();
assert.equal(root, unit.exports.Main.value);
assert.equal(root, unit.exports.unit_root.value);
assert.equal(root, unit.exports.main());
for (const [index, value] of expected.entries()) {
  if (value !== null) assert.equal(unit.exports.get_export(index), value, `export ${index}`);
}
console.log("GENERATED-SINGLE-UNIT-OK", expectedArgs.join(","));

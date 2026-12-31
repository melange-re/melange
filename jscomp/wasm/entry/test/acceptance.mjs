import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const [zPath, mainPath] = process.argv.slice(2);
const zBytes = readFileSync(zPath);
const mainBytes = readFileSync(mainPath);
assert.equal(WebAssembly.validate(zBytes), true);
assert.equal(WebAssembly.validate(mainBytes), true);
const zModule = await WebAssembly.compile(zBytes);
const mainModule = await WebAssembly.compile(mainBytes);

const z = await WebAssembly.instantiate(zModule, {});
const zRoot = z.exports.main();
assert.equal(z.exports.Main.value, zRoot);
assert.equal(z.exports.unit_root.value, zRoot);
assert.equal(z.exports.main(), zRoot);
assert.equal(z.exports.Main.value, zRoot);

const main = await WebAssembly.instantiate(mainModule, {
  "melange.unit.Z": {
    unit_root: z.exports.unit_root,
    register_Z: z.exports.register_Z,
    initialize: z.exports.initialize,
    ocaml_exception: z.exports.ocaml_exception,
  },
});
let mainRoot;
try {
  mainRoot = main.exports.main();
} catch (error) {
  console.log("PARTIAL_MAIN_ROOT", Array.from({ length: 9 }, (_, index) => main.exports.get_export(index)));
  console.log("Z_REF", z.exports.get_export(1), "Z_X_AFTER_ERROR", main.exports.get_export(6));
  throw error;
}
const expected = [5, 1, 7, 9, 5, 1, 6, 11];
for (let index = 0; index < expected.length; index++) {
  assert.equal(main.exports.get_export(index), expected[index], `main root export ${index}`);
}
assert.equal(z.exports.get_export(3), z.exports.get_export(4), "recursive cons tail preserves identity");
assert.equal(main.exports.get_export(8), z.exports.get_export(1), "ML module alias reaches the same exported ref");
z.exports.register_Z(zRoot);
main.exports.register_Main(mainRoot);
assert.equal(main.exports.Main.value, mainRoot);
assert.equal(main.exports.Main.value, main.exports.unit_root.value);
assert.equal(main.exports.main(), mainRoot);
assert.equal(z.exports.main(), zRoot);
console.log("COMPILER-GENERATED-TWO-UNIT-OK: root aliases, idempotent main and dependency initialization are preserved under explicit global/function/tag linkage");

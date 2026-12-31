import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const [zPath, bPath, cPath, aPath] = process.argv.slice(2);
function generated(path) {
  const bytes = readFileSync(path);
  assert.equal(WebAssembly.validate(bytes), true, path);
  return WebAssembly.compile(bytes);
}
function imports(moduleName, unit) {
  return {
    unit_root: unit.exports.unit_root,
    [`register_${moduleName}`]: unit.exports[`register_${moduleName}`],
    initialize: unit.exports.initialize,
    ocaml_exception: unit.exports.ocaml_exception,
  };
}

const z = await WebAssembly.instantiate(await generated(zPath), {});
const b = await WebAssembly.instantiate(await generated(bPath), { "melange.unit.Z_shared_root": imports("Z_shared_root", z) });
const c = await WebAssembly.instantiate(await generated(cPath), { "melange.unit.B_reexport": imports("B_reexport", b) });
const a = await WebAssembly.instantiate(await generated(aPath), {
  "melange.unit.B_reexport": imports("B_reexport", b),
  "melange.unit.C_reexport": imports("C_reexport", c),
});

// Initialize every provider exactly once in DAG order, then the diamond top.
z.exports.main();
b.exports.main();
c.exports.main();
const root = a.exports.main();
assert.equal(a.exports.main(), root);
assert.equal(a.exports.get_export(0), 1);
assert.equal(a.exports.get_export(1), 1);
assert.equal(a.exports.get_export(2), 301);
assert.equal(a.exports.get_export(3), 401);
assert.equal(a.exports.get_export(4), z.exports.get_export(2));
assert.equal(a.exports.get_export(5), z.exports.get_export(2));
assert.equal(b.exports.ocaml_exception, z.exports.ocaml_exception);
assert.equal(c.exports.ocaml_exception, z.exports.ocaml_exception);
assert.equal(a.exports.ocaml_exception, z.exports.ocaml_exception);
console.log("REAL-STRUCTURED-REEXPORT-IDENTITY-OK Z/B/C/A native tag, payload and exact original mutable-cell identity");

const unorderedZ = await WebAssembly.instantiate(await generated(zPath), {});
const unorderedB = await WebAssembly.instantiate(await generated(bPath), {
  "melange.unit.Z_shared_root": imports("Z_shared_root", unorderedZ),
});
assert.throws(() => unorderedB.exports.main(), Error, "pre-provider initialization must fail");
assert.throws(() => unorderedB.exports.main(), Error, "failed order cannot report readiness");
const failedRoot = unorderedB.exports.unit_root.value;
// After in-order startup has already failed, its poisoned state stays closed,
// even if the provider later initializes; the registered root must not change.
assert.equal(unorderedZ.exports.main(), unorderedZ.exports.main());
assert.throws(() => unorderedB.exports.main(), Error, "poisoned initialization cannot report readiness");
assert.equal(unorderedB.exports.unit_root.value, failedRoot);
console.log("OUT-OF-ORDER-INIT-BLOCKED-NO-UNINITIALIZED-ROOT");

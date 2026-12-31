import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const [zPath, bridgePath, leafPath] = process.argv.slice(2);
const generated = (path) => {
  const bytes = readFileSync(path);
  assert.equal(WebAssembly.validate(bytes), true, path);
  return WebAssembly.compile(bytes);
};
const z = await WebAssembly.instantiate(await generated(zPath), {});
const bridge = await WebAssembly.instantiate(await generated(bridgePath), {
  "melange.unit.Z": {
    unit_root: z.exports.unit_root,
    register_Z: z.exports.register_Z,
    initialize: z.exports.initialize,
    ocaml_exception: z.exports.ocaml_exception,
  },
});
const leaf = await WebAssembly.instantiate(await generated(leafPath), {
  "melange.unit.Bridge": {
    unit_root: bridge.exports.unit_root,
    register_Bridge: bridge.exports.register_Bridge,
    initialize: bridge.exports.initialize,
    ocaml_exception: bridge.exports.ocaml_exception,
  },
});

// Initialize each producer exactly once in dependency order. Consumers see
// non-null, already-registered roots; out-of-order consumers still fail closed.
z.exports.main();
bridge.exports.main();
const leafRoot = leaf.exports.main();
assert.equal(leafRoot, leaf.exports.unit_root.value);
assert.equal(leafRoot, leaf.exports.Main.value);
assert.equal(leaf.exports.main(), leafRoot);
assert.equal(leaf.exports.get_export(1), 23);
assert.equal(bridge.exports.ocaml_exception, z.exports.ocaml_exception);
assert.equal(leaf.exports.ocaml_exception, bridge.exports.ocaml_exception);
assert.equal(leaf.exports.ocaml_exception, z.exports.ocaml_exception);
console.log("REAL-THREE-UNIT-FORWARDING-OK native canonical tag and original aggregate preserved through Z -> Bridge -> Leaf");

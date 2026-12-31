import assert from "node:assert/strict";
import { __melange_wasm_composition as linked } from "./forward-linked/run.mjs";

const z = linked.instances.get("Z_shared_root");
const b = linked.instances.get("B_reexport");
const c = linked.instances.get("C_reexport");
const a = linked.instances.get("A_forward");
assert.ok(z && b && c && a);
assert.deepEqual(linked.manifest.initialization_order,
  ["Z_shared_root", "B_reexport", "C_reexport", "A_forward"]);
assert.equal(linked.roots.size, 4);
for (const [name, unit] of [["B_reexport", b], ["C_reexport", c], ["A_forward", a]]) {
  const root = linked.roots.get(name);
  assert.equal(root, unit.exports.Main.value);
  assert.equal(root, unit.exports.unit_root.value);
  assert.equal(unit.exports.main(), root, `${name} initializes/aliases exactly one retained root`);
}
assert.equal(a.exports.get_export(0), 1, "left forwarded exception keeps aggregate identity");
assert.equal(a.exports.get_export(1), 1, "right forwarded exception keeps aggregate identity");
assert.equal(a.exports.get_export(2), 301);
assert.equal(a.exports.get_export(3), 401);
assert.equal(a.exports.get_export(4), z.exports.get_export(2), "left shared cell identity");
assert.equal(a.exports.get_export(5), z.exports.get_export(2), "right shared cell identity");
assert.equal(b.exports.get_export(3), z.exports.get_export(2));
assert.equal(c.exports.get_export(3), z.exports.get_export(2));
const busyTag = linked.manifest.import_edges.find(edge => edge.consumer === "A_forward" && edge.kind === "tag");
assert.equal(busyTag.provider, "B_reexport");
assert.equal(busyTag.provider_export, "ocaml_exception");
assert.equal(busyTag.namespace, "melange.unit.B_reexport");
for (const [consumer, expected] of [["Z_shared_root", 0], ["B_reexport", 4], ["C_reexport", 4], ["A_forward", 7]]) {
  const snapshot = linked.manifest.import_edges.filter(edge => edge.consumer === consumer);
  assert.equal(snapshot.length, expected, `${consumer} exact declarative root and tag obligations`);
}
for (const consumer of ["B_reexport", "C_reexport", "A_forward"]) {
  assert.ok(linked.manifest.import_edges.some(edge => edge.consumer === consumer && edge.kind === "tag"));
}
console.log(JSON.stringify({ status: "forward-source-bounded-composition-observed",
  left: 1, right: 1, dense: [301, 401], shared_cell_identity: true,
  forwarded_tag_identity: true, initialization_order: linked.manifest.initialization_order }));

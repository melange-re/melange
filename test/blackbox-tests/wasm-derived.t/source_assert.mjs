import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { __melange_wasm_composition as linked } from "./run.mjs";

// Verify the actual bytes before Node's lossy UTF-8 replacement can hide a
// non-JSON/raw-CMI digest identity in the generated artifact.
const manifestText = new TextDecoder("utf-8", { fatal: true }).decode(
  readFileSync(new URL("./link-manifest.json", import.meta.url)));
assert.deepEqual(JSON.parse(manifestText), linked.manifest);

const z = linked.instances.get("Z_wasm_shared");
const main = linked.instances.get("A_wasm_main");
assert.ok(z && main, "both real source units must be instantiated");
assert.deepEqual(linked.manifest.initialization_order, ["Z_wasm_shared", "A_wasm_main"]);
assert.deepEqual(linked.manifest.instantiation_order, ["Z_wasm_shared", "A_wasm_main"]);
assert.equal(linked.roots.size, 2);

const zMain = z.exports.main();
const mainMain = main.exports.main();
assert.equal(zMain, linked.roots.get("Z_wasm_shared"));
assert.equal(mainMain, linked.roots.get("A_wasm_main"));
assert.equal(zMain, z.exports.Main.value);
assert.equal(zMain, z.exports.unit_root.value);
assert.equal(mainMain, main.exports.Main.value);
assert.equal(mainMain, main.exports.unit_root.value);
assert.equal(z.exports.main(), zMain);
assert.equal(main.exports.main(), mainMain);

const expected = [5, 1, 7, 9, 5, 1, 6, 11];
for (let index = 0; index < expected.length; index++) {
  assert.equal(main.exports.get_export(index), expected[index], `real source export ${index}`);
}
assert.equal(z.exports.get_export(3), z.exports.get_export(4), "shared cyclic cons tail identity");
assert.equal(main.exports.get_export(8), z.exports.get_export(1), "Main/Alias reaches identical mutable cell");
z.exports.register_Z_wasm_shared(zMain);
main.exports.register_A_wasm_main(mainMain);
assert.equal(z.exports.main(), zMain);
assert.equal(main.exports.main(), mainMain);

const rootEdges = linked.manifest.import_edges.filter(edge => edge.consumer === "A_wasm_main");
assert.equal(rootEdges.length, 4, "exactly global/register/initialize plus native tag");
for (const [name, kind] of [["unit_root", "global"], ["register_Z_wasm_shared", "function"], ["initialize", "function"], ["ocaml_exception", "tag"]]) {
  assert.ok(rootEdges.some(edge => edge.provider === "Z_wasm_shared" && edge.namespace === "melange.unit.Z_wasm_shared" &&
    edge.import_name === name && edge.provider_export === name && edge.kind === kind),
    `missing raw root requirement ${name}:${kind}`);
}
assert.equal(linked.manifest.import_edges.filter(edge => edge.consumer === "Z_wasm_shared").length, 0);
for (let index = 0; index < expected.length; index++) {
  assert.equal(main.exports.get_export(index), expected[index], `idempotent export ${index}`);
}
console.log(JSON.stringify({ status: "real-source-bounded-composition-observed", values: expected,
  shared_cycle_identity: true, shared_mutable_alias_identity: true, idempotent: true,
  root_order: linked.manifest.initialization_order }));

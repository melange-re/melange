import { __melange_wasm_composition as composition } from "./run.mjs";

function expect(condition, message) { if (!condition) throw new Error(message); }
function number(unit, index) {
  return new WebAssembly.Global({value:"i32", mutable:false}, unit.exports.get_export(index)).value;
}
const provider = composition.instances.get("Z_boundary_external_record");
const consumer = composition.instances.get("Z_boundary_record_consumer");
const typeOnly = composition.instances.get("Z_boundary_type_only_record_consumer");
if (composition.roots.has("Z_boundary_type_only_record_consumer")) {
  expect(typeOnly, "type-only record unit must instantiate");
  expect(composition.manifest.initialization_order.length === 1, "CMI type annotation creates no runtime dependency");
  expect(composition.manifest.import_edges.length === 0, "type-only record has no runtime import edges");
  expect(number(typeOnly, 0) === 13, "external type-only local parameter and mutation");
  console.log(JSON.stringify({status: "PASS", type_only_value: 13, runtime_dependencies: 0}));
} else {
  expect(provider && consumer, "runtime-record units instantiated");
  expect(number(consumer, 1) === 4, "external record read before mutation");
  expect(number(consumer, 2) === 1, "local typed function parameter mutation");
  expect(number(consumer, 4) === 2, "global typed function parameter mutation");
  expect(provider.exports.main() === provider.exports.main(), "runtime record root is idempotent");
  console.log(JSON.stringify({status: "PASS", local_before: 4, local_after: 1, global_after: 2}));
}

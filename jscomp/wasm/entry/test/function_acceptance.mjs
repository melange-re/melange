import { readFileSync } from "node:fs";

function expect(condition, message) { if (!condition) throw new Error(message); }
async function runCase(path, name, expected) {
  let unit, graph;
  if (path.endsWith(".mjs")) {
    const adapter = await import(path);
    graph = adapter.__melange_wasm_composition;
    expect(graph && graph.manifest && graph.manifest.initialization_order.join() === name, "trusted linked unit/order " + name);
    unit = graph.instances.get(name);
  }
  let bytes;
  if (!unit) {
    bytes = new Uint8Array(readFileSync(path));
    let compiled;
    try { compiled = await WebAssembly.compile(bytes); }
    catch (error) {
      expect(error instanceof WebAssembly.CompileError, "compiler failure was not CompileError: " + error);
      throw error;
    }
    const root = new WebAssembly.Global({value:"externref", mutable:true}, null);
    unit = await WebAssembly.instantiate(compiled, {"melange.internal":{root}});
  }
  expect(unit && unit.compiled instanceof WebAssembly.Module, "real compiled module " + name);
  if (bytes) expect(bytes[0] === 0 && bytes[1] === 0x61 && bytes[2] === 0x73 && bytes[3] === 1, "Wasm magic " + name);
  const root = unit.exports.main();
  expect(root !== null && root !== undefined && unit.exports.main() === root, "idempotent GC root " + name);
  if (graph) {
    expect(root === graph.roots.get(name), "registered root " + name);
  }
  const values = expected.map(([index, value]) => {
    const encoded = unit.exports.get_export(index);
    const actual = new WebAssembly.Global({value:"i32", mutable:false}, encoded).value;
    expect(actual === value, `${name} export ${index}: expected ${value}, got ${String(actual)}`);
    return actual;
  });
  return {name, values, linked:Boolean(graph), root_idempotent:true, unit};
}
const paths = process.argv.slice(2);
expect(paths.length === 4, "four actual function Wasm files or linker run.mjs inputs");
const effects = await runCase(paths[0], "Function_effects", [21,2122,136,2122,212223,6,42,16,26].map((value, index) => [index, value])
  .concat([[10,10], [11,10], [12,10]]));
const prefixes = await runCase(paths[1], "Function_prefix", Array.from({length:15}, (_, index) => [index + 1, 136]));
// Actual exports 0/1/6/7/8 contain typed functions, not numeric results.
const over = await runCase(paths[2], "Function_over", [
  [2,1020304],[3,1020304],[4,1020304],[5,1020304],
  [9,1],[10,1000010],[11,1000010],
]);
const over_unit = over.unit;
delete over.unit;
const pending = over_unit.exports.get_export(7);
expect(typeof pending === "object" && pending !== null && pending === over_unit.exports.get_export(8),
  "genuine arity-two pending closure must preserve typed alias identity");
const effects_unit = effects.unit;
delete effects.unit;
const activation = effects_unit.exports.get_export(9);
expect(typeof activation === "object" && activation !== null &&
  activation === effects_unit.exports.get_export(9), "typed zero-stage activation export");
delete prefixes.unit;
const data = await runCase(paths[3], "Function_data_boundaries", [[4,5],[5,10],[6,8],[7,9],[8,51089]]);
delete data.unit;
console.log(JSON.stringify({effects, prefixes, over, data, over_pending_alias_identity:true, activation_typed_closure:true}));

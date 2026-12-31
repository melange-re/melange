// Browser-portable semantics: generated OCaml performs every closure call.
// This host observes exported integers and typed references, never invokes them.
function expect(condition, message) { if (!condition) throw new Error(message); }
function observed(unit, expected) {
  return expected.map((value, index) => {
    const actual = unit.exports.get_export(index);
    expect(actual === value, `${index}: expected ${value}, got ${String(actual)}`);
    return actual;
  });
}
export async function runCurriedSemanticChecks(composition) {
  const helpers = composition.instances.get("Z_function_helpers");
  const provider = composition.instances.get("Z_function_provider");
  const consumer = composition.instances.get("A_function_consumer");
  expect(helpers && provider && consumer, "three real unit instances");
  const order = "Z_function_helpers,Z_function_provider,A_function_consumer";
  expect(composition.manifest.initialization_order.join(",") === order, order);
  const identity = (unit, i, j) => {
    const left = unit.exports.get_export(i);
    const right = unit.exports.get_export(j);
    expect(typeof left === "object" && left !== null, `typed closure ref ${i}`);
    expect(left === right, `closure identity ${i}/${j}`);
  };
  for (const [name, unit] of [["Z_function_helpers", helpers], ["Z_function_provider", provider], ["A_function_consumer", consumer]]) {
    const root = unit.exports.main();
    expect(root === composition.roots.get(name), `${name} root`);
    expect(root === unit.exports.Main.value && root === unit.exports.unit_root.value, `${name} aliases`);
    expect(unit.exports.main() === root, `${name} initialization idempotence`);
  }
  // These bindings are ordered actual compiler source exports. No host-side
  // invented export names or dynamic closure-call convention is used.
  identity(provider, 3, 4);
  identity(provider, 8, 9);
  identity(helpers, 4, 5); // multilevel_pending / multilevel_pending_alias
  identity(helpers, 7, 8); // isolated_stage_pending / isolated_stage_pending_alias
  expect(helpers.exports.get_export(6) === 15, "three-level closure completion");
  expect(helpers.exports.get_export(9) === 23, "source-generated staged call");
  expect(helpers.exports.get_export(10) === 7, "independent structured const");
  const values = observed(consumer, [40,5,304,506,136,8,708,708,10,6,1,5,11,111,1320,11]);
  expect(provider.exports.ocaml_exception === consumer.exports.ocaml_exception,
    "same canonical original exception tag");
  // Do not reinitialize or retry source calls after observing mutation.
  return {status:"curried-real-source-composition-observed", values,
    staged_closure_reference_identity:true, shared_ref_result:values[14],
    staged_source_result:23, const_from_independent_source:7,
    multilevel_source_result:15,
    canonical_tag_identity:true, same_original_rethrow:values[15],
    initialization_order:composition.manifest.initialization_order};
}

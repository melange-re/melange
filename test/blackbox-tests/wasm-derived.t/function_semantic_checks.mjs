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
  const provider = composition.instances.get("Z_function_provider");
  const consumer = composition.instances.get("A_function_consumer");
  expect(provider && consumer, "two real unit instances");
  const order = "Z_function_provider,A_function_consumer";
  expect(composition.manifest.initialization_order.join(",") === order, order);
  const identity = (unit, i, j) => {
    const left = unit.exports.get_export(i);
    const right = unit.exports.get_export(j);
    expect(typeof left === "object" && left !== null, `typed closure ref ${i}`);
    expect(left === right, `closure identity ${i}/${j}`);
  };
  for (const [name, unit] of [["Z_function_provider", provider], ["A_function_consumer", consumer]]) {
    const root = unit.exports.main();
    expect(root === composition.roots.get(name), `${name} root`);
    expect(root === unit.exports.Main.value && root === unit.exports.unit_root.value, `${name} aliases`);
    expect(unit.exports.main() === root, `${name} initialization idempotence`);
  }
  // Indices are taken from the real parser/PPX/Lambda capture exports header.
  identity(provider, 15, 16); // binary / binary_alias
  identity(provider, 21, 22); // shared_nested / shared_nested_alias
  identity(provider, 4, 5); // multilevel_pending / multilevel_pending_alias
  identity(provider, 8, 9); // isolated_stage_pending / isolated_stage_pending_alias
  expect(provider.exports.get_export(6) === 15, "three-level closure completion");
  expect(provider.exports.get_export(10) === 23, "source-generated staged call");
  expect(provider.exports.get_export(11) === 7, "independent structured const");
  const values = observed(consumer,
    [40,5,304,506,136,8,708,708,10,6,1,5,11,111,1320,11,15,23,7]);
  expect(provider.exports.ocaml_exception === consumer.exports.ocaml_exception,
    "same canonical original exception tag");
  // Source exports 16/17/18 of the consumer independently observe values from
  // beyond the provider's first 16 source names.
  expect(values[16] === 15 && values[17] === 23 && values[18] === 7,
    "unrelated exports beyond source name 16");
  // Do not reinitialize or retry source calls after observing mutation.
  return {status:"curried-real-source-composition-observed", values,
    staged_closure_reference_identity:true, shared_ref_result:values[14],
    unrelated_exports_beyond_16:values.slice(16),
    staged_source_result:23, const_from_independent_source:7,
    multilevel_source_result:15,
    canonical_tag_identity:true, same_original_rethrow:values[15],
    initialization_order:composition.manifest.initialization_order};
}

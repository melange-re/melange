function expect(condition, message) { if (!condition) throw new Error(message); }
export async function runCurriedSemanticChecks(composition) {
  expect(composition.manifest.instantiation_order.join(",") ===
    "Z_structured_provider,A_structured_consumer", "structured source initialization order");
  for (const name of ["Z_structured_provider", "A_structured_consumer"]) {
    const unit = composition.instances.get(name);
    const root = unit.exports.main();
    expect(root !== null && root === composition.roots.get(name), `${name}: composed root`);
    expect(unit.exports.main() === root, `${name}: idempotent initialization`);
  }
  const consumer = composition.instances.get("A_structured_consumer");
  const expected = [8, 708, 708, 304, 708, 708, 708, 708, 30, 6, 13, 20, 1, 5, 11, 111];
  const values = expected.map((value, index) => {
    const encoded = consumer.exports.get_export(index);
    const actual = new WebAssembly.Global({value:"i32", mutable:false}, encoded).value;
    expect(actual === value, `structured source export ${index}: ${value}, got ${String(actual)}`);
    return actual;
  });
  const provider = composition.instances.get("Z_structured_provider");
  expect(provider.exports.get_export(6) === provider.exports.get_export(7),
    "structured shared closure alias identity");
  expect(provider.exports.get_export(12) === provider.exports.get_export(13),
    "zero-stage activation result alias identity");
  return {status: "PASS", values, staged_closure_reference_identity: true,
    imported_projection_partial: values[3], recursion: values[13], mutual: values.slice(14, 16),
    activation_direct_partial_overapplied: values[8],
    structured_source_bounded: true};
}

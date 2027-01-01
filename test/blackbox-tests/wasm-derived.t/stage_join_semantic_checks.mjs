function expect(condition, message) { if (!condition) throw new Error(message); }

export async function runStageJoinSemanticChecks(composition) {
  expect(composition.manifest.instantiation_order.join(",") ===
    "Z_stage_join_provider,A_stage_join_consumer", "stage-join source initialization order");
  for (const name of ["Z_stage_join_provider", "A_stage_join_consumer"]) {
    const unit = composition.instances.get(name);
    const root = unit.exports.main();
    expect(root !== null && root === composition.roots.get(name), `${name}: composed root`);
    expect(unit.exports.main() === root, `${name}: idempotent initialization`);
  }
  const consumer = composition.instances.get("A_stage_join_consumer");
  const expected = [16, 6, 26, 16, 16, 26, 6];
  const values = expected.map((value, index) => {
    const encoded = consumer.exports.get_export(index);
    const actual = new WebAssembly.Global({value:"i32", mutable:false}, encoded).value;
    expect(actual === value, `stage-join export ${index}: ${value}, got ${String(actual)}`);
    return actual;
  });
  return {status: "PASS", values, complete_stage_join: true,
    differing_initial_stages: true, differing_residual_stages: true};
}

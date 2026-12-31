#!/usr/bin/env bash
set -euo pipefail
# Both tools must come from the same compiler-libs build as this checkout.
# Accept the linker itself, whose path locates this Dune build context.
build_root=$(CDPATH= cd -- "$(dirname -- "${1:?usage: test_source_cmi.sh LINKER}")/../../.." && pwd)
source_root=$(cd "$(dirname "$0")" && pwd)
compiler="$build_root/bin/melc.exe"
linker="$build_root/jscomp/wasm/link/melange_wasm_link.exe"
node_bin=/Users/anmonteiro/.nix-profile/bin/node
for tool in "$compiler" "$linker" "$node_bin"; do
  test -x "$tool"
done
export MELANGELIB="$build_root/jscomp/stdlib/.stdlib.objs/melange"
work=$(mktemp -d "${TMPDIR:-/tmp}/wasm-link-source-cmi.XXXXXX")
trap 'printf '"'"'SOURCE_CMI_WORK=%s\n'"'"' "$work"; if [ -z "${WASM_KEEP_TEST_WORK:-}" ]; then rm -rf "$work"; fi' EXIT
mkdir -p "$work/artifacts"
for unit in z a; do
  (cd "$work" && "$compiler" -I "$work" --experimental-wasm-lowering artifacts \
    -o "${unit}_cmi_producer.js" "$source_root/${unit}_cmi_producer.ml")
done
cmi_z="$work/z_cmi_producer.cmi"
cmi_a="$work/a_cmi_producer.cmi"
test -f "$cmi_z" && test -f "$cmi_a"
"$node_bin" "$source_root/make_artifact_manifest.mjs" "$work/pair.mwlink" \
  A_cmi_producer Z_cmi_producer "$work/artifacts/Z_cmi_producer.cmw" "$cmi_z" \
  A_cmi_producer "$work/artifacts/A_cmi_producer.cmw" "$cmi_a"
"$linker" validate "$work/pair.mwlink"
"$linker" compose "$work/pair.mwlink" "$work/artifacts"
"$node_bin" --input-type=module -e '
  import { readFileSync } from "node:fs";
  const manifest = JSON.parse(readFileSync(process.argv[1], "utf8"));
  const provider = manifest.type_checks.find(unit => unit.module === "Z_cmi_producer");
  const partial = provider.values.find(value => value.source_name === "partial");
  if (partial.arity !== 1 || partial.language_result !== "apply(predef:int,[])")
    throw new Error("partial application lost its exact CMI residual arrow");
  const nested = provider.values.find(value => value.source_name === "return_add");
  if (nested.arity !== 1 || nested.language_result !== "arrow(poly0(apply(predef:int,[])),arrow(poly0(apply(predef:int,[])),apply(predef:int,[])))"
      || nested.language_shape.parameters.length !== 3)
    throw new Error("nested closure lost the source-stage CMI prefix or residual arrow");
  const consumer = manifest.type_checks.find(unit => unit.module === "A_cmi_producer");
  for (const name of ["apply", "through_partial"])
    if (consumer.values.find(value => value.source_name === name).arity !== 1)
      throw new Error("consumer direct CMI arrow proof missing");
  console.log("PASS actual compiler CMI/CMW two-unit producer/link validation");
' "$work/artifacts/link-manifest.json"
for runtime in "$node_bin" /Users/anmonteiro/.nix-profile/bin/bun; do
  "$runtime" --input-type=module -e '
    import { readFileSync } from "node:fs";
    import { dirname } from "node:path";
    import { pathToFileURL } from "node:url";
    const manifest = JSON.parse(readFileSync(process.argv[1], "utf8"));
    if (manifest.assurance !== "bounded-cmi" ||
        !manifest.type_checks.every(unit => unit.local_cmi_checked && !unit.transitive_type_closure_checked))
      throw new Error("missing bounded real CMI evidence");
    const adapter = await import(pathToFileURL(dirname(process.argv[1]) + "/run.mjs"));
    const graph = adapter.__melange_wasm_composition;
    for (const name of ["Z_cmi_producer", "A_cmi_producer"]) {
      const unit = graph.instances.get(name);
      const root = unit.exports.main();
      if (!unit || root !== graph.roots.get(name) || unit.exports.main() !== root)
        throw new Error("source-unit initialization/root mismatch: " + name);
    }
    const consumer = graph.instances.get("A_cmi_producer");
    for (let index = 0; index < 3; index++) {
      const value = consumer.exports.get_export(index);
      if (value === null || typeof value !== "object")
        throw new Error("real source export " + index + " is not a typed closure reference");
    }
    for (const [index, expected] of [[3, 42], [4, 42], [5, 18]]) {
      const actual = consumer.exports.get_export(index);
      if (typeof actual !== "number" || actual !== expected)
        throw new Error("real source call mismatch at export " + index + ": " + String(actual));
    }
    if (graph.instances.get("Z_cmi_producer").exports.ocaml_exception !== consumer.exports.ocaml_exception)
      throw new Error("source units have different exception identity");
    console.log("PASS bounded real CMI composition and Node/Bun runtime", process.argv[2]);
  ' "$work/artifacts/link-manifest.json" "$runtime"
done

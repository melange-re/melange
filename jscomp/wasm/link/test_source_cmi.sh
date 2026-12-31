#!/usr/bin/env bash
set -euo pipefail
# Both tools must come from the same compiler-libs build as this checkout.
build_root=$(cd "${1:?usage: test_source_cmi.sh BUILD_ROOT}" && pwd)
source_root=$(cd "$(dirname "$0")" && pwd)
compiler="$build_root/bin/melc.exe"
linker="$build_root/jscomp/wasm/link/melange_wasm_link.exe"
node_bin=/Users/anmonteiro/.nix-profile/bin/node
for tool in "$compiler" "$linker" "$node_bin"; do
  test -x "$tool"
done
export MELANGELIB="$build_root/jscomp/stdlib/.stdlib.objs/melange"
work=$(mktemp -d "${TMPDIR:-/tmp}/wasm-link-source-cmi.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/artifacts"
for unit in z a; do
  (cd "$work" && "$compiler" -I "$work" --experimental-wasm-lowering artifacts \
    -o "$unit.js" "$source_root/${unit}_cmi_producer.ml")
done
cmi_z=$(find "$work" -maxdepth 3 -name Z_cmi_producer.cmi -print -quit)
cmi_a=$(find "$work" -maxdepth 3 -name A_cmi_producer.cmi -print -quit)
test -f "$cmi_z" && test -f "$cmi_a"
"$node_bin" "$source_root/make_artifact_manifest.mjs" "$work/pair.mwlink" \
  A_cmi_producer Z_cmi_producer "$work/artifacts/Z_cmi_producer.cmw" "$cmi_z" \
  A_cmi_producer "$work/artifacts/A_cmi_producer.cmw" "$cmi_a"
"$linker" validate "$work/pair.mwlink"
"$linker" compose "$work/pair.mwlink" "$work/artifacts"
"$node_bin" --input-type=module -e '
  import { readFileSync } from "node:fs";
  const manifest = JSON.parse(readFileSync(process.argv[1], "utf8"));
  const provider = manifest.cmi.find(unit => unit.module === "Z_cmi_producer");
  const partial = provider.values.find(value => value.source_name === "partial");
  if (partial.arity !== 1 || partial.language_result !== "predef:int")
    throw new Error("partial application lost its exact CMI residual arrow");
  const nested = provider.values.find(value => value.source_name === "return_add");
  if (nested.arity !== 1 || nested.language_result !== "arrow(predef:int,arrow(predef:int,predef:int))"
      || nested.language_shape.parameters.length !== 3)
    throw new Error("nested closure lost the source-stage CMI prefix or residual arrow");
  const consumer = manifest.cmi.find(unit => unit.module === "A_cmi_producer");
  for (const name of ["apply", "through_partial"])
    if (consumer.values.find(value => value.source_name === name).arity !== 1)
      throw new Error("consumer direct CMI arrow proof missing");
  console.log("PASS actual compiler CMI/CMW two-unit producer/link validation; execution not claimed");
' "$work/artifacts/link-manifest.json"

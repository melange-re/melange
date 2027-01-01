#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../../../.." && pwd)"
source_dir="$root/jscomp/wasm/probes/variant-contract/fixtures"
compiler="$root/_build/default/bin/melc.exe"
probe="$root/_build/default/jscomp/wasm/probes/variant-contract/probe.exe"
negative_probe="$root/_build/default/jscomp/wasm/probes/variant-contract/negative_probe.exe"
lambda_probe="$root/_build/default/jscomp/wasm/probes/variant-contract/lambda_probe.exe"
work="$root/_build/variant-contract-probe"
rm -rf "$work"
mkdir -p "$work"
cd "$root"
dune build jscomp/wasm/probes/variant-contract jscomp/wasm/capture jscomp/wasm/lowering
includes=(
  -nostdlib
  -I "$root/_build/default/jscomp/stdlib/.stdlib.objs/byte"
  -I "$root/_build/default/jscomp/stdlib/.stdlib.objs/melange"
  -I "$root/_build/default/runtime/stdlib"
)
compile_fixture() {
  local name="$1" output="$2"
  mkdir -p "$output"
  "$compiler" "${includes[@]}" -I "$work/variant_provider-capture" \
    --experimental-wasm-lambda-capture="$output" \
    -o "$output/$name.js" "$source_dir/$name.ml"
}
for name in variant_rec variant_payload variant_provider variant_shapes variant_consumer variant_lambda; do
  baseline="$work/$name-baseline"
  capture="$work/$name-capture"
  mkdir -p "$baseline" "$capture"
  "$compiler" "${includes[@]}" -I "$work/variant_provider-capture" \
    -o "$baseline/$name.js" "$source_dir/$name.ml"
  compile_fixture "$name" "$capture"
  for extension in js cmj cmi; do
    cmp "$baseline/$name.$extension" "$capture/$name.$extension"
  done
  dependencies=()
  if test "$name" = variant_consumer; then
    dependencies=("$work/variant_provider-capture/variant_provider.cmi")
  fi
  "$probe" "$capture/$name.cmi" "$capture/$name.cmt" "${dependencies[@]}"
done
"$lambda_probe" "$work/variant_lambda-capture/variant_lambda.cmi" \
  "$work/variant_lambda-capture/variant_lambda.cmt" \
  "$root/_build/default/jscomp/stdlib/.stdlib.objs/melange"
for name in variant_reject_arity variant_reject_private variant_reject_gadt \
  variant_reject_inline_record variant_reject_record variant_reject_extension; do
  baseline="$work/$name-baseline"
  capture="$work/$name-capture"
  mkdir -p "$baseline" "$capture"
  "$compiler" "${includes[@]}" -o "$baseline/$name.js" "$source_dir/$name.ml"
  compile_fixture "$name" "$capture"
  for extension in js cmj cmi; do
    cmp "$baseline/$name.$extension" "$capture/$name.$extension"
  done
  case "$name" in
    variant_reject_arity | variant_reject_private | variant_reject_gadt | variant_reject_inline_record)
      "$negative_probe" source "$capture/$name.cmi" "$capture/$name.cmt"
      "$negative_probe" declaration "$capture/$name.cmi" "$capture/$name.cmt"
      ;;
    variant_reject_record)
      "$negative_probe" declaration "$capture/$name.cmi" "$capture/$name.cmt"
      ;;
    variant_reject_extension)
      "$negative_probe" source "$capture/$name.cmi" "$capture/$name.cmt"
      ;;
  esac
  unexpected="$(find "$baseline" "$capture" -mindepth 1 -maxdepth 1 -type f \
    ! -name '*.js' ! -name '*.cmj' ! -name '*.cmi' ! -name '*.cmt' ! -name '*.cmti' \
    ! -name '*.lambda-capture' -print)"
  test -z "$unexpected"
  unexpected="$(find "$baseline" "$capture" -mindepth 1 -maxdepth 1 ! -type f -print)"
  test -z "$unexpected"
done
node --no-warnings -e '
  const assert = require("node:assert/strict");
  for (let index = 1; index + 1 < process.argv.length; index += 2) {
    const file = process.argv[index];
    const expected = process.argv[index + 1];
    const m = require(file);
    assert.equal(m.result, 42, file);
    console.log("JavaScript oracle: 42 for", expected);
  }
' "$work/variant_rec-baseline/variant_rec.js" variant_rec \
  "$work/variant_consumer-baseline/variant_consumer.js" variant_consumer \
  "$work/variant_lambda-baseline/variant_lambda.js" variant_lambda
node --no-warnings -e '
  const assert = require("node:assert/strict");
  const m = require(process.argv[1]);
  const expected = Array.from({ length: 16 }, (_, index) => index + 1)
    .reduce((total, value) => total + value, 0);
  assert.equal(expected, 136);
  assert.equal(m.applied, expected);
  const values = [];
  for (let rest = m.results; rest !== 0; rest = rest.tl) {
    assert.ok(rest && typeof rest === "object");
    values.push(rest.hd);
    assert.ok(values.length <= 17, "cyclic or overlong result list");
  }
  assert.deepEqual(values, Array(17).fill(expected));
  console.log("full and zero-through-sixteen residual function payloads:", expected);
' "$work/variant_payload-baseline/variant_payload.js"
generated="$(find "$work" -type f \( -name '*.wasm' -o -name '*.cmw' \) -print)"
test -z "$generated"
printf 'variant contract probe: PASS (source CMI/CMT and direct Lambda, no CMW/Wasm emitted)\n'

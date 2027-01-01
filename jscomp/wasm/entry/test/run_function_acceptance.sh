#!/usr/bin/env bash
# Real source capture, separate lowering and existing source-artifact linker.
set -euo pipefail
CC="${1:?compiler}"; ROOT="${2:?source root}"; BUILD="${3:?build root}"
WORK="${INTEGRATION_OUTPUT_DIR:?run from run.sh}/functions"
mkdir -p "$WORK"
for name in function_prefix function_over function_effects function_data_boundaries; do
  case "$name" in
    function_prefix) module_name=Function_prefix ;;
    function_over) module_name=Function_over ;;
    function_effects) module_name=Function_effects ;;
    function_data_boundaries) module_name=Function_data_boundaries ;;
  esac
  base="$WORK/captures/$name"
  mkdir -p "$base/work/out" "$base/work/capture" "$base/units"
  cp "$ROOT/jscomp/wasm/entry/test/$name.ml" "$base/work/$name.ml"
  (cd "$base/work" && "$CC" -w -a -I out "$name.ml" -o "out/$name.js")
  cp "$base/work/out/$name.js" "$base/$name.before.js"
  cp "$base/work/out/$name.cmj" "$base/$name.before.cmj"
  (cd "$base/work" && "$CC" -w -a -I out --experimental-wasm-lambda-capture capture \
    "$name.ml" -o "out/$name.js")
  cmp "$base/$name.before.js" "$base/work/out/$name.js"
  cmp "$base/$name.before.cmj" "$base/work/out/$name.cmj"
  (cd "$base" && "$CC" -w -a -I work/out --experimental-wasm-lowering units \
    "work/$name.ml" -o "work/out/$name.js")
  cmp "$base/$name.before.js" "$base/work/out/$name.js"
  cmp "$base/$name.before.cmj" "$base/work/out/$name.cmj"
  node "$ROOT/jscomp/wasm/link/make_artifact_manifest.mjs" "$WORK/$name.mwlink" \
    $module_name $module_name "$base/units/$module_name.cmw" "$base/work/out/$name.cmi"
  "$BUILD/jscomp/wasm/link/melange_wasm_link.exe" validate "$WORK/$name.mwlink"
  mkdir -p "$WORK/$name"
  "$BUILD/jscomp/wasm/link/melange_wasm_link.exe" compose "$WORK/$name.mwlink" "$WORK/$name"
  cp "$ROOT/jscomp/wasm/entry/test/function_acceptance.mjs" "$WORK/$name/"
  sha256sum "$base/$name.before.js" "$base/$name.before.cmj" "$base/units/$module_name.cmw" > "$base/before.sha256"
done
: >"$WORK/runtime-results.txt"
for runtime in node bun; do
  runner=("$runtime")
  if [ "$runtime" = bun ]; then runner=(bun --bun); fi
  printf '%s\n' "$runtime" >>"$WORK/runtime-results.txt"
  "${runner[@]}" "$ROOT/jscomp/wasm/entry/test/function_acceptance.mjs" \
    "$WORK/function_effects/run.mjs" \
    "$WORK/function_prefix/run.mjs" \
    "$WORK/function_over/run.mjs" \
    "$WORK/function_data_boundaries/run.mjs" >>"$WORK/runtime-results.txt"
done

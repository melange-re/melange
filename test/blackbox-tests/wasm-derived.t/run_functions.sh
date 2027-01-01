#!/usr/bin/env bash
# Real CMI units. Browser callers reuse function_semantic_checks.mjs.
set -euo pipefail
source_dir="$(cd "$(dirname "$0")" && pwd -P)"
root="${2:-${DUNE_SOURCEROOT:-$(cd "$source_dir/../../.." && pwd -P)}}"
cc="${1:-$root/_build/default/bin/melc.exe}"
build_root="$(cd "$(dirname "$cc")/.." && pwd -P)"
cc="$build_root/bin/$(basename "$cc")"
work="${3:-$PWD/functions}"
if [ -e "$work" ]; then
  printf 'function evidence output must not already exist: %s\n' "$work" >&2
  exit 2
fi
mkdir -p "$work/default/work/out" "$work/capture/work/out" "$work/capture/work/capture" "$work/lower/work/out" "$work/lower/work/units" "$work/linked" "$work/linked-stage" "$work/node_modules"
work="$(cd "$work" && pwd -P)"
linker="${4:-$build_root/jscomp/wasm/link/melange_wasm_link.exe}"
runtime_root="${MELANGE_WASM_D_SOURCE_ROOT:-${DUNE_SOURCEROOT:-${MELANGE_WASM_SOURCE_ROOT:-$root}}}"
runtime_package="$build_root/runtime-export/x/node_modules/melange.js"
if [ ! -r "$runtime_package/curry.js" ]; then
  runtime_package="$runtime_root/node_modules/melange.js"
fi
test -r "$runtime_package/curry.js"
ln -s "$runtime_package" "$work/node_modules/melange.js"
export NODE_PATH="$work/node_modules${NODE_PATH:+:$NODE_PATH}"
export MELANGELIB="$build_root/jscomp/stdlib/.stdlib.objs/melange${MELANGELIB:+:$MELANGELIB}"
for name in Z_structured_provider A_structured_consumer Z_stage_join_provider A_stage_join_consumer; do
  source="$runtime_root/test/blackbox-tests/wasm-derived.t/$name.ml"
  (
    cd "$work/default/work"
    "$cc" -I out -o out/"$name".js "$source"
  )
  (
    cd "$work/capture/work"
    "$cc" -I out --experimental-wasm-lambda-capture capture -o out/"$name".js "$source"
  )
  sha256sum "$source" "$work/default/work/out/$name.js" "$work/default/work/out/$name.cmj"
  cmp "$work/default/work/out/$name.js" "$work/capture/work/out/$name.js"
  cmp "$work/default/work/out/$name.cmj" "$work/capture/work/out/$name.cmj"
done
# These are valid ordinary compiler inputs even on a base whose source Wasm
# producer still rejects the independent >16-name root representation.
node "$source_dir/structured_js_assert.cjs" "$work/default/work/out" > "$work/node-reference.json"
bun --bun "$source_dir/structured_js_assert.cjs" "$work/default/work/out" bun > "$work/bun-reference.json"
cmp "$work/node-reference.json" "$work/bun-reference.json"
cat "$work/node-reference.json"
node "$source_dir/stage_join_js_assert.cjs" "$work/default/work/out" > "$work/stage-node-reference.json"
bun --bun "$source_dir/stage_join_js_assert.cjs" "$work/default/work/out" bun > "$work/stage-bun-reference.json"
cmp "$work/stage-node-reference.json" "$work/stage-bun-reference.json"
cat "$work/stage-node-reference.json"
for name in Z_structured_provider A_structured_consumer Z_stage_join_provider A_stage_join_consumer; do
  source="$runtime_root/test/blackbox-tests/wasm-derived.t/$name.ml"
  (
    cd "$work/lower/work"
    "$cc" -I out --experimental-wasm-lowering units -o out/"$name".js "$source"
  )
  cmp "$work/default/work/out/$name.js" "$work/lower/work/out/$name.js"
  cmp "$work/default/work/out/$name.cmj" "$work/lower/work/out/$name.cmj"
  test -s "$work/lower/work/units/$name.cmw"
  test -s "$work/lower/work/units/$name.wasm"
  cp "$work/lower/work/units/$name.cmw" "$work/$name.first.cmw"
  cp "$work/lower/work/units/$name.wasm" "$work/$name.first.wasm"
  (
    cd "$work/lower/work"
    "$cc" -I out --experimental-wasm-lowering units -o out/"$name".js "$source"
  )
  cmp "$work/$name.first.cmw" "$work/lower/work/units/$name.cmw"
  cmp "$work/$name.first.wasm" "$work/lower/work/units/$name.wasm"
  cmp "$work/default/work/out/$name.js" "$work/lower/work/out/$name.js"
  cmp "$work/default/work/out/$name.cmj" "$work/lower/work/out/$name.cmj"
done
printf 'FUNCTION_STRUCTURED_AND_STAGE_JOIN_REPEATED_IDENTITY_OK\n'
node "$runtime_root/jscomp/wasm/link/make_artifact_manifest.mjs" "$work/units.mwlink" A_structured_consumer \
  Z_structured_provider "$work/lower/work/units/Z_structured_provider.cmw" "$work/lower/work/out/Z_structured_provider.cmi" \
  A_structured_consumer "$work/lower/work/units/A_structured_consumer.cmw" "$work/lower/work/out/A_structured_consumer.cmi"
"$linker" validate "$work/units.mwlink"
"$linker" compose "$work/units.mwlink" "$work/linked"
cp "$source_dir/function_semantic_checks.mjs" "$source_dir/stage_join_semantic_checks.mjs" "$source_dir/function_source_assert.mjs" "$work/linked/"
node --no-warnings "$work/linked/function_source_assert.mjs"
bun --bun "$work/linked/function_source_assert.mjs"
node "$runtime_root/jscomp/wasm/link/make_artifact_manifest.mjs" "$work/stage-units.mwlink" A_stage_join_consumer \
  Z_stage_join_provider "$work/lower/work/units/Z_stage_join_provider.cmw" "$work/lower/work/out/Z_stage_join_provider.cmi" \
  A_stage_join_consumer "$work/lower/work/units/A_stage_join_consumer.cmw" "$work/lower/work/out/A_stage_join_consumer.cmi"
"$linker" validate "$work/stage-units.mwlink"
"$linker" compose "$work/stage-units.mwlink" "$work/linked-stage"
cp "$source_dir/function_semantic_checks.mjs" "$source_dir/stage_join_semantic_checks.mjs" "$source_dir/function_source_assert.mjs" "$work/linked-stage/"
node --no-warnings "$work/linked-stage/function_source_assert.mjs" stage
bun --bun "$work/linked-stage/function_source_assert.mjs" stage
printf 'FUNCTION_STRUCTURED_AND_STAGE_JOIN_NODE_BUN_DONE\n'

# A real two-unit CMI dependency cannot legitimize an opaque structured export.
# Ordinary JS/CMJ for both units remains valid and unchanged on rejection.
negative_work="$work/structured-provider-rejection"
mkdir -p "$negative_work/js" "$negative_work/units"
for name in Z_unsupported_structured_provider A_unsupported_structured_consumer; do
  "$cc" -I "$negative_work/js" "$runtime_root/test/blackbox-tests/wasm-derived.t/$name.ml" \
    -o "$negative_work/js/$name.js"
  cp "$negative_work/js/$name.js" "$negative_work/$name.before.js"
  cp "$negative_work/js/$name.cmj" "$negative_work/$name.before.cmj"
done
if "$cc" -I "$negative_work/js" --experimental-wasm-lowering "$negative_work/units" \
  "$runtime_root/test/blackbox-tests/wasm-derived.t/Z_unsupported_structured_provider.ml" \
  -o "$negative_work/js/Z_unsupported_structured_provider.js" \
  >"$negative_work/provider.stdout" 2>"$negative_work/provider.stderr"; then
  printf 'opaque structured provider unexpectedly emitted Wasm/CMW\n' >&2
  exit 1
fi
grep -F 'structured binding does not establish its callable provenance' "$negative_work/provider.stderr"
if find "$negative_work/units" -type f \( -name '*.wasm' -o -name '*.cmw' \) -print -quit | grep -q .; then
  printf 'opaque structured provider emitted an artifact\n' >&2
  exit 1
fi
for name in Z_unsupported_structured_provider A_unsupported_structured_consumer; do
  cmp "$negative_work/$name.before.js" "$negative_work/js/$name.js"
  cmp "$negative_work/$name.before.cmj" "$negative_work/js/$name.cmj"
done
printf 'FUNCTION_STRUCTURED_PROVIDER_REJECTION_AND_UNCHANGED_CAPTURE_OK\n'

# An imported real-CMI non-callable parameter must not launder a callable
# container.  The provider and consumer remain valid ordinary JS/CMJ units.
boundary_work="$work/structured-boundary-parameter-rejection"
name=A_unsupported_boundary_parameter
mkdir -p "$boundary_work/js" "$boundary_work/units"
"$cc" -I "$boundary_work/js" \
  "$runtime_root/test/blackbox-tests/wasm-derived.t/Z_boundary_provider.ml" \
  -o "$boundary_work/js/Z_boundary_provider.js"
"$cc" -I "$boundary_work/js" \
  "$runtime_root/test/blackbox-tests/wasm-derived.t/$name.ml" \
  -o "$boundary_work/js/$name.js"
cp "$boundary_work/js/$name.js" "$boundary_work/$name.before.js"
cp "$boundary_work/js/$name.cmj" "$boundary_work/$name.before.cmj"
if "$cc" -I "$boundary_work/js" --experimental-wasm-lowering "$boundary_work/units" \
  "$runtime_root/test/blackbox-tests/wasm-derived.t/$name.ml" \
  -o "$boundary_work/js/$name.js" \
  >"$boundary_work/consumer.stdout" 2>"$boundary_work/consumer.stderr"; then
  printf 'real-CMI callable parameter laundering unexpectedly emitted Wasm/CMW\n' >&2
  exit 1
fi
grep -F 'application argument erases callable provenance at a non-callable parameter boundary' \
  "$boundary_work/consumer.stderr"
if find "$boundary_work/units" -type f \( -name '*.wasm' -o -name '*.cmw' \) -print -quit | grep -q .; then
  printf 'real-CMI callable parameter laundering emitted an artifact\n' >&2
  exit 1
fi
cmp "$boundary_work/$name.before.js" "$boundary_work/js/$name.js"
cmp "$boundary_work/$name.before.cmj" "$boundary_work/js/$name.cmj"
printf 'FUNCTION_BOUNDARY_REAL_CMI_REJECTION_AND_UNCHANGED_CAPTURE_OK\n'

for name in A_unsupported_structured_mutation A_unsupported_structured_raw_nested_mutation A_unsupported_structured_raw_import_mutation A_unsupported_structured_raw_record_mutation A_unsupported_structured_raw_computed_local_mutation A_unsupported_structured_raw_computed_import_mutation A_unsupported_structured_raw_branch_import_mutation; do
  mutation_work="$work/$name-rejection"
  mkdir -p "$mutation_work/js" "$mutation_work/units"
  mutation_source="$runtime_root/test/blackbox-tests/wasm-derived.t/$name.ml"
  "$cc" -I "$work/lower/work/out" "$mutation_source" \
    -o "$mutation_work/js/$name.js"
  cp "$mutation_work/js/$name.js" "$mutation_work/$name.before.js"
  cp "$mutation_work/js/$name.cmj" "$mutation_work/$name.before.cmj"
  if "$cc" -I "$work/lower/work/out" --experimental-wasm-lowering "$mutation_work/units" \
    "$mutation_source" -o "$mutation_work/js/$name.js" \
    >"$mutation_work/consumer.stdout" 2>"$mutation_work/consumer.stderr"; then
    printf 'structured mutation unexpectedly emitted Wasm/CMW: %s\n' "$name" >&2
    exit 1
  fi
  grep -F 'mutation of a callable-containing container is outside the typed call subset' \
    "$mutation_work/consumer.stderr"
  if find "$mutation_work/units" -type f \( -name '*.wasm' -o -name '*.cmw' \) -print -quit | grep -q .; then
    printf 'structured mutation emitted an artifact: %s\n' "$name" >&2
    exit 1
  fi
  cmp "$mutation_work/$name.before.js" "$mutation_work/js/$name.js"
  cmp "$mutation_work/$name.before.cmj" "$mutation_work/js/$name.cmj"
  printf 'FUNCTION_STRUCTURED_MUTATION_REJECTION_AND_UNCHANGED_CAPTURE module=%s\n' "$name"
done
printf 'FUNCTION-RAW-BRANCH-IMPORT-REJECTED\n'

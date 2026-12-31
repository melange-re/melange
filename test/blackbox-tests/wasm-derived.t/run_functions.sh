#!/usr/bin/env bash
# Real CMI units. Browser callers reuse function_semantic_checks.mjs.
set -euo pipefail
source_dir="$(cd "$(dirname "$0")" && pwd -P)"
root="${2:-$(cd "$source_dir/../../.." && pwd -P)}"
cc="${1:-$root/_build/default/bin/melc.exe}"
work="${3:-$PWD/functions}"
rm -rf "$work"
mkdir -p "$work/default/work/out" "$work/capture/work/out" "$work/capture/work/capture" "$work/lower/work/out" "$work/lower/work/units" "$work/linked" "$work/node_modules"
work="$(cd "$work" && pwd -P)"
build_root="$(cd "$(dirname "$cc")/.." && pwd -P)"
linker="${4:-$build_root/jscomp/wasm/link/melange_wasm_link.exe}"
ln -s "$root/node_modules/melange.js" "$work/node_modules/melange.js"
export NODE_PATH="$work/node_modules${NODE_PATH:+:$NODE_PATH}"
export MELANGELIB="$build_root/jscomp/stdlib/.stdlib.objs/melange${MELANGELIB:+:$MELANGELIB}"
for name in Z_function_provider A_function_consumer; do
  source="$root/test/blackbox-tests/wasm-derived.t/$name.ml"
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
node "$source_dir/function_js_assert.mjs" "$work/default/work/out" node > "$work/node-reference.json"
bun --bun "$source_dir/function_js_assert.mjs" "$work/default/work/out" bun > "$work/bun-reference.json"
cmp "$work/node-reference.json" "$work/bun-reference.json"
cat "$work/node-reference.json"
for name in Z_function_provider A_function_consumer; do
  source="$root/test/blackbox-tests/wasm-derived.t/$name.ml"
  (
    cd "$work/lower/work"
    "$cc" -I out --experimental-wasm-lowering units -o out/"$name".js "$source"
  )
  cmp "$work/default/work/out/$name.js" "$work/lower/work/out/$name.js"
  cmp "$work/default/work/out/$name.cmj" "$work/lower/work/out/$name.cmj"
  test -s "$work/lower/work/units/$name.cmw"
  test -s "$work/lower/work/units/$name.wasm"
done
node "$root/jscomp/wasm/link/make_artifact_manifest.mjs" "$work/units.mwlink" A_function_consumer \
  Z_function_provider "$work/lower/work/units/Z_function_provider.cmw" "$work/lower/work/out/Z_function_provider.cmi" \
  A_function_consumer "$work/lower/work/units/A_function_consumer.cmw" "$work/lower/work/out/A_function_consumer.cmi"
"$linker" validate "$work/units.mwlink"
"$linker" compose "$work/units.mwlink" "$work/linked"
cp "$source_dir/function_semantic_checks.mjs" "$source_dir/function_source_assert.mjs" "$work/linked/"
node --no-warnings "$work/linked/function_source_assert.mjs"
bun --bun "$work/linked/function_source_assert.mjs"
printf 'FUNCTION_TWO_UNIT_NODE_BUN_DONE\n'

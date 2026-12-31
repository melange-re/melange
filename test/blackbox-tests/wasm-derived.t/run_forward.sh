#!/usr/bin/env bash
set -euo pipefail
source_dir=$(pwd -P)
if [ -z "${INSIDE_DUNE:-}" ]; then
  workspace_root=$(cd "$source_dir/../../.." && pwd)
  export INSIDE_DUNE="${MELANGE_WASM_BUILD_ROOT:-$workspace_root/_build/default}"
fi
compiler_root=${MELANGE_WASM_C_ROOT:-${MELANGE_WASM_ROOT:-$INSIDE_DUNE}}
if [ -x "$compiler_root/bin/melc.exe" ] && [ -d "$compiler_root/jscomp/stdlib/.stdlib.objs/melange" ]; then
  :
elif [ -x "$compiler_root/_build/default/bin/melc.exe" ] && [ -d "$compiler_root/_build/default/jscomp/stdlib/.stdlib.objs/melange" ]; then
  compiler_root="$compiler_root/_build/default"
else
  printf 'cannot resolve actual compiler and stdlib below %s\n' "$compiler_root" >&2
  exit 64
fi
if [ -n "${MELANGE_WASM_D_SOURCE_ROOT:-}" ]; then
  helper_root="$MELANGE_WASM_D_SOURCE_ROOT/jscomp/wasm/link"
else
  helper_root="${DUNE_SOURCEROOT:?set MELANGE_WASM_D_SOURCE_ROOT or run through Dune}/jscomp/wasm/link"
fi
if [ ! -f "$helper_root/make_artifact_manifest.mjs" ]; then
  printf 'missing committed linker test helper: %s\n' "$helper_root/make_artifact_manifest.mjs" >&2
  exit 64
fi
compiler="$compiler_root/bin/melc.exe"
linker="$INSIDE_DUNE/jscomp/wasm/link/melange_wasm_link.exe"
node_bin=/Users/anmonteiro/.nix-profile/bin/node
bun_bin=/Users/anmonteiro/.nix-profile/bin/bun
rm -rf forward-baseline forward-shared forward-units forward-linked forward-deterministic
rm -f forward-units.mwlink forward-compiler.log
mkdir -p forward-baseline forward-shared forward-units forward-linked forward-deterministic
export MELANGELIB="$compiler_root/jscomp/stdlib/.stdlib.objs/melange"
log="$source_dir/forward-compiler.log"
: > "$log"
compile_flags=(-I "$source_dir/forward-shared")
compile_js() {
  local module=$1
  "$compiler" "${compile_flags[@]}" -o "$source_dir/forward-shared/$module.js" "$source_dir/$module.ml" >> "$log" 2>&1
  cp "$source_dir/forward-shared/$module.js" "$source_dir/forward-baseline/$module.js"
  cp "$source_dir/forward-shared/$module.cmj" "$source_dir/forward-baseline/$module.cmj"
}
compile_wasm() {
  local module=$1
  "$compiler" "${compile_flags[@]}" --experimental-wasm-lowering "$source_dir/forward-units" \
    -o "$source_dir/forward-shared/$module.js" "$source_dir/$module.ml" >> "$log" 2>&1
  cmp "$source_dir/forward-baseline/$module.js" "$source_dir/forward-shared/$module.js"
  cmp "$source_dir/forward-baseline/$module.cmj" "$source_dir/forward-shared/$module.cmj"
  cp "$source_dir/forward-units/$module.cmw" "$source_dir/forward-deterministic/$module.cmw"
  cp "$source_dir/forward-units/$module.wasm" "$source_dir/forward-deterministic/$module.wasm"
}
for module in Z_shared_root B_reexport C_reexport A_forward; do compile_js "$module"; compile_wasm "$module"; done
for module in Z_shared_root B_reexport C_reexport A_forward; do compile_wasm "$module"; done
for module in Z_shared_root B_reexport C_reexport A_forward; do
  cmp "$source_dir/forward-deterministic/$module.cmw" "$source_dir/forward-units/$module.cmw"
  cmp "$source_dir/forward-deterministic/$module.wasm" "$source_dir/forward-units/$module.wasm"
done
"$node_bin" "$helper_root/make_artifact_manifest.mjs" "$source_dir/forward-units.mwlink" A_forward \
  A_forward "$source_dir/forward-units/A_forward.cmw" "$source_dir/forward-shared/A_forward.cmi" \
  B_reexport "$source_dir/forward-units/B_reexport.cmw" "$source_dir/forward-shared/B_reexport.cmi" \
  Z_shared_root "$source_dir/forward-units/Z_shared_root.cmw" "$source_dir/forward-shared/Z_shared_root.cmi" \
  C_reexport "$source_dir/forward-units/C_reexport.cmw" "$source_dir/forward-shared/C_reexport.cmi"
"$linker" validate "$source_dir/forward-units.mwlink"
"$linker" compose "$source_dir/forward-units.mwlink" "$source_dir/forward-linked"
cp "$source_dir/forward_assert.mjs" "$source_dir/forward-linked/forward_assert.mjs"
"$node_bin" --no-warnings "$source_dir/forward-linked/forward_assert.mjs"
"$bun_bin" "$source_dir/forward-linked/forward_assert.mjs"
printf '%s\n' 'FORWARD_SOURCE_TESTS_DONE'

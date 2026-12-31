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
d_source_root=${MELANGE_WASM_D_SOURCE_ROOT:-$INSIDE_DUNE}
compiler="$compiler_root/bin/melc.exe"
linker="$INSIDE_DUNE/jscomp/wasm/link/melange_wasm_link.exe"
node_bin=/Users/anmonteiro/.nix-profile/bin/node
bun_bin=/Users/anmonteiro/.nix-profile/bin/bun
mkdir -p baseline shared units linked deterministic
export MELANGELIB="$compiler_root/jscomp/stdlib/.stdlib.objs/melange"
compiler_log="$source_dir/compiler-driver.log"
: > "$compiler_log"
compile_unit() {
  local module=$1
  local source_file="$source_dir/$module.ml"
  local output="$source_dir/shared/${module}.js"
  if [ "$module" = A_wasm_main ]; then
    "$compiler" -I "$source_dir/shared" -o "$output" "$source_file" >> "$compiler_log" 2>&1
  else
    "$compiler" -o "$output" "$source_file" >> "$compiler_log" 2>&1
  fi
  cp "$output" "$source_dir/baseline/${module}.js"
  cp "$source_dir/shared/${module}.cmj" "$source_dir/baseline/${module}.cmj"
}
compile_wasm_unit() {
  local module=$1
  local source_file="$source_dir/$module.ml"
  local output="$source_dir/shared/${module}.js"
  if [ "$module" = A_wasm_main ]; then
    "$compiler" -I "$source_dir/shared" --experimental-wasm-lowering "$source_dir/units" -o "$output" "$source_file" >> "$compiler_log" 2>&1
  else
    "$compiler" --experimental-wasm-lowering "$source_dir/units" -o "$output" "$source_file" >> "$compiler_log" 2>&1
  fi
  cmp "$source_dir/baseline/${module}.js" "$output"
  cmp "$source_dir/baseline/${module}.cmj" "$source_dir/shared/${module}.cmj"
}
compile_unit Z_wasm_shared
compile_unit A_wasm_main
compile_unit Init_failure
compile_unit Other_tagged
compile_wasm_unit Z_wasm_shared
compile_wasm_unit A_wasm_main
compile_wasm_unit Init_failure
compile_wasm_unit Other_tagged
printf '%s\n' 'JS_AND_CMJ_UNCHANGED'
cp "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/deterministic/Z_wasm_shared.cmw"
cp "$source_dir/units/A_wasm_main.cmw" "$source_dir/deterministic/A_wasm_main.cmw"
cp "$source_dir/units/Init_failure.cmw" "$source_dir/deterministic/Init_failure.cmw"
cp "$source_dir/units/Other_tagged.cmw" "$source_dir/deterministic/Other_tagged.cmw"
cp "$source_dir/units/Z_wasm_shared.wasm" "$source_dir/deterministic/Z_wasm_shared.wasm"
cp "$source_dir/units/A_wasm_main.wasm" "$source_dir/deterministic/A_wasm_main.wasm"
cp "$source_dir/units/Init_failure.wasm" "$source_dir/deterministic/Init_failure.wasm"
cp "$source_dir/units/Other_tagged.wasm" "$source_dir/deterministic/Other_tagged.wasm"
compile_wasm_unit Z_wasm_shared
compile_wasm_unit A_wasm_main
compile_wasm_unit Init_failure
compile_wasm_unit Other_tagged
for module in Z_wasm_shared A_wasm_main Init_failure Other_tagged; do
  cmp "$source_dir/deterministic/$module.cmw" "$source_dir/units/$module.cmw"
  cmp "$source_dir/deterministic/$module.wasm" "$source_dir/units/$module.wasm"
done
printf '%s\n' 'SOURCE_CMW_AND_WASM_DETERMINISTIC'
"$node_bin" "$d_source_root/jscomp/wasm/link/make_artifact_manifest.mjs" \
  "$source_dir/units.mwlink" A_wasm_main \
  A_wasm_main "$source_dir/units/A_wasm_main.cmw" "$source_dir/shared/A_wasm_main.cmi" \
  Z_wasm_shared "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/shared/Z_wasm_shared.cmi"
"$linker" validate "$source_dir/units.mwlink"
"$linker" compose "$source_dir/units.mwlink" "$source_dir/linked"
cp "$source_dir/source_assert.mjs" "$source_dir/linked/source_assert.mjs"
"$node_bin" --no-warnings "$source_dir/linked/source_assert.mjs"
"$bun_bin" "$source_dir/linked/source_assert.mjs"
mkdir -p "$source_dir/linked-fail"
"$node_bin" "$d_source_root/jscomp/wasm/link/make_artifact_manifest.mjs" \
  "$source_dir/units-fail.mwlink" A_wasm_main \
  A_wasm_main "$source_dir/units/A_wasm_main.cmw" "$source_dir/shared/A_wasm_main.cmi" \
  Init_failure "$source_dir/units/Init_failure.cmw" "$source_dir/shared/Init_failure.cmi" \
  Z_wasm_shared "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/shared/Z_wasm_shared.cmi"
printf '%s\n' 'r Init_failure' >> "$source_dir/units-fail.mwlink"
"$linker" validate "$source_dir/units-fail.mwlink"
"$linker" compose "$source_dir/units-fail.mwlink" "$source_dir/linked-fail"
"$node_bin" "$d_source_root/jscomp/wasm/link/expect_link_failure.mjs" \
  "$source_dir/linked-fail/run.mjs" RuntimeError Exception
"$bun_bin" "$d_source_root/jscomp/wasm/link/expect_link_failure.mjs" \
  "$source_dir/linked-fail/run.mjs" RuntimeError Exception
"$node_bin" --no-warnings "$source_dir/init_failure_assert.mjs" "$source_dir/units/Init_failure.wasm"
"$bun_bin" "$source_dir/init_failure_assert.mjs" "$source_dir/units/Init_failure.wasm"

mkdir -p "$source_dir/negative/compiler" "$source_dir/negative/cmi" "$source_dir/negative/result" "$source_dir/negative/tagged"
cp "$source_dir/units/Z_wasm_shared.wasm" "$source_dir/negative/compiler/Z_wasm_shared.wasm"
"$node_bin" "$source_dir/mutate_source_artifact.mjs" compiler "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/negative/compiler/Z_wasm_shared.cmw"
"$node_bin" "$d_source_root/jscomp/wasm/link/make_artifact_manifest.mjs" "$source_dir/negative/compiler/units.mwlink" A_wasm_main \
  A_wasm_main "$source_dir/units/A_wasm_main.cmw" "$source_dir/shared/A_wasm_main.cmi" \
  Z_wasm_shared "$source_dir/negative/compiler/Z_wasm_shared.cmw" "$source_dir/shared/Z_wasm_shared.cmi"
bash "$source_dir/expect_source_failure.sh" "compiler syntax" "$source_dir/negative/compiler/failure.log" \
  "$linker" compose "$source_dir/negative/compiler/units.mwlink" "$source_dir/negative/compiler"

cp "$source_dir/units/Z_wasm_shared.wasm" "$source_dir/negative/cmi/Z_wasm_shared.wasm"
"$node_bin" "$source_dir/mutate_source_artifact.mjs" cmi_digest "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/negative/cmi/Z_wasm_shared.cmw"
"$node_bin" "$d_source_root/jscomp/wasm/link/make_artifact_manifest.mjs" "$source_dir/negative/cmi/units.mwlink" A_wasm_main \
  A_wasm_main "$source_dir/units/A_wasm_main.cmw" "$source_dir/shared/A_wasm_main.cmi" \
  Z_wasm_shared "$source_dir/negative/cmi/Z_wasm_shared.cmw" "$source_dir/shared/Z_wasm_shared.cmi"
bash "$source_dir/expect_source_failure.sh" "own CMI digest differs" "$source_dir/negative/cmi/failure.log" \
  "$linker" compose "$source_dir/negative/cmi/units.mwlink" "$source_dir/negative/cmi"

cp "$source_dir/units/Z_wasm_shared.wasm" "$source_dir/negative/result/Z_wasm_shared.wasm"
"$node_bin" "$source_dir/mutate_source_artifact.mjs" result_type "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/negative/result/Z_wasm_shared.cmw"
"$node_bin" "$d_source_root/jscomp/wasm/link/make_artifact_manifest.mjs" "$source_dir/negative/result/units.mwlink" A_wasm_main \
  A_wasm_main "$source_dir/units/A_wasm_main.cmw" "$source_dir/shared/A_wasm_main.cmi" \
  Z_wasm_shared "$source_dir/negative/result/Z_wasm_shared.cmw" "$source_dir/shared/Z_wasm_shared.cmi"
bash "$source_dir/expect_source_failure.sh" "closure result relation differs" "$source_dir/negative/result/failure.log" \
  "$linker" compose "$source_dir/negative/result/units.mwlink" "$source_dir/negative/result"

"$node_bin" "$d_source_root/jscomp/wasm/link/make_artifact_manifest.mjs" "$source_dir/negative/tagged/units.mwlink" A_wasm_main \
  A_wasm_main "$source_dir/units/A_wasm_main.cmw" "$source_dir/shared/A_wasm_main.cmi" \
  Other_tagged "$source_dir/units/Other_tagged.cmw" "$source_dir/shared/Other_tagged.cmi" \
  Z_wasm_shared "$source_dir/units/Z_wasm_shared.cmw" "$source_dir/shared/Z_wasm_shared.cmi"
printf '%s\n' 'r Other_tagged' >> "$source_dir/negative/tagged/units.mwlink"
"$linker" validate "$source_dir/negative/tagged/units.mwlink"
"$linker" compose "$source_dir/negative/tagged/units.mwlink" "$source_dir/negative/tagged"
"$node_bin" "$source_dir/mutate_source_composition.mjs" "$source_dir/negative/tagged"
"$node_bin" "$d_source_root/jscomp/wasm/link/expect_link_failure.mjs" \
  "$source_dir/negative/tagged/run.mjs" RuntimeError Exception
"$bun_bin" "$d_source_root/jscomp/wasm/link/expect_link_failure.mjs" \
  "$source_dir/negative/tagged/run.mjs" RuntimeError Exception
printf '%s\n' 'DEDICATED_REAL_SOURCE_TESTS_DONE'

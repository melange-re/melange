#!/usr/bin/env bash
set -euo pipefail
source_root=$(pwd)
test -d "$source_root/jscomp/wasm/entry/test"
if [ -x "$source_root/bin/melc.exe" ]; then
  build_root="$source_root"
else
  build_root="$source_root/_build/default"
fi
compiler="$build_root/bin/melc.exe"
work=$(mktemp -d)
mkdir -p "$work/baseline" "$work/units" "$work/shared"
export MELANGELIB="$build_root/jscomp/stdlib/.stdlib.objs/melange"
printf 'INTEGRATION_OUTPUT_DIR=%s\n' "$work"

for unit in z main; do
  (cd "$work" && "$compiler" -I "$work/shared" -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cp "$work/shared/$unit.js" "$work/shared/$unit.cmj" "$work/baseline/"
done

for unit in z main; do
  (cd "$work" && "$compiler" -I "$work/shared" --experimental-wasm-lowering units -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cmp "$work/baseline/$unit.js" "$work/shared/$unit.js"
  cmp "$work/baseline/$unit.cmj" "$work/shared/$unit.cmj"
done

# A real three-unit chain: Z -> Bridge -> Leaf.  D's synthetic-forwarding
# fixtures are not used here (that separate suite remains source_acceptance=false).
for unit in bridge leaf; do
  (cd "$work" && "$compiler" -I "$work/shared" -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cp "$work/shared/$unit.js" "$work/shared/$unit.cmj" "$work/baseline/"
  (cd "$work" && "$compiler" -I "$work/shared" --experimental-wasm-lowering units -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cmp "$work/baseline/$unit.js" "$work/shared/$unit.js"
  cmp "$work/baseline/$unit.cmj" "$work/shared/$unit.cmj"
done

# Structured mutable-cell reexports: no scalar substitute for the original
# source cell, which is ordinal 2 in Z_shared_root (ordinal 1 is the exception).
for unit in z_shared_root b_reexport c_reexport a_forward; do
  (cd "$work" && "$compiler" -I "$work/shared" -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cp "$work/shared/$unit.js" "$work/shared/$unit.cmj" "$work/baseline/"
  (cd "$work" && "$compiler" -I "$work/shared" --experimental-wasm-lowering units -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cmp "$work/baseline/$unit.js" "$work/shared/$unit.js"
  cmp "$work/baseline/$unit.cmj" "$work/shared/$unit.cmj"
done

shasum -a 256 "$work/units/Z.wasm" "$work/units/Z.cmw" "$work/units/Main.wasm" "$work/units/Main.cmw" \
  "$work/units/Bridge.wasm" "$work/units/Bridge.cmw" "$work/units/Leaf.wasm" "$work/units/Leaf.cmw" \
  "$work/units/Z_shared_root.wasm" "$work/units/Z_shared_root.cmw" "$work/units/B_reexport.wasm" "$work/units/B_reexport.cmw" \
  "$work/units/C_reexport.wasm" "$work/units/C_reexport.cmw" "$work/units/A_forward.wasm" "$work/units/A_forward.cmw"
node_bin=/Users/anmonteiro/.nix-profile/bin/node
bun_bin=/Users/anmonteiro/.nix-profile/bin/bun
"$node_bin" --no-warnings jscomp/wasm/entry/test/acceptance.mjs "$work/units/Z.wasm" "$work/units/Main.wasm"
"$node_bin" --no-warnings jscomp/wasm/entry/test/forwarding.mjs "$work/units/Z.wasm" "$work/units/Bridge.wasm" "$work/units/Leaf.wasm"
"$node_bin" --no-warnings jscomp/wasm/entry/test/identity.mjs "$work/units/Z_shared_root.wasm" "$work/units/B_reexport.wasm" "$work/units/C_reexport.wasm" "$work/units/A_forward.wasm"
"$bun_bin" jscomp/wasm/entry/test/acceptance.mjs "$work/units/Z.wasm" "$work/units/Main.wasm"
"$bun_bin" jscomp/wasm/entry/test/forwarding.mjs "$work/units/Z.wasm" "$work/units/Bridge.wasm" "$work/units/Leaf.wasm"
"$bun_bin" jscomp/wasm/entry/test/identity.mjs "$work/units/Z_shared_root.wasm" "$work/units/B_reexport.wasm" "$work/units/C_reexport.wasm" "$work/units/A_forward.wasm"

# These remain actual parser/PPX/typing/Simplif captures. Expected numbers are
# only checked at the private numeric-index observer, not a public JS value ABI.
for unit in minimal closure_min locals_min array_min eh_min tail_min init_fail; do
  case "$unit" in
    minimal) module_name=Minimal ;;
    closure_min) module_name=Closure_min ;;
    locals_min) module_name=Locals_min ;;
    array_min) module_name=Array_min ;;
    eh_min) module_name=Eh_min ;;
    tail_min) module_name=Tail_min ;;
    init_fail) module_name=Init_fail ;;
  esac
  (cd "$work" && "$compiler" --experimental-wasm-lowering units -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  args=()
  case "$unit" in
    minimal) args=(40 42) ;;
    closure_min) args=(_ _ 5) ;;
    locals_min) args=(_ _ _ 23 11 6 4) ;;
    array_min) args=(_ 1 5 10 3) ;;
    eh_min) args=(_ _ 1 _ _ 1) ;;
    tail_min) args=(_ 0) ;;
    init_fail)
      "$node_bin" --no-warnings jscomp/wasm/entry/test/acceptance_init_failure.mjs "$work/units/$module_name.wasm"
      "$bun_bin" jscomp/wasm/entry/test/acceptance_init_failure.mjs "$work/units/$module_name.wasm"
      continue ;;
  esac
  "$node_bin" --no-warnings jscomp/wasm/entry/test/acceptance_single.mjs "$work/units/$module_name.wasm" "${args[@]}"
  "$bun_bin" jscomp/wasm/entry/test/acceptance_single.mjs "$work/units/$module_name.wasm" "${args[@]}"
done

cp "$work/units/Minimal.wasm" "$work/Minimal.wasm.first"
cp "$work/units/Minimal.cmw" "$work/Minimal.cmw.first"
(cd "$work" && "$compiler" --experimental-wasm-lowering units -o shared/minimal.js "$source_root/jscomp/wasm/entry/test/minimal.ml")
cmp "$work/Minimal.wasm.first" "$work/units/Minimal.wasm"
cmp "$work/Minimal.cmw.first" "$work/units/Minimal.cmw"

mkdir "$work/unsupported"
if (cd "$work" && "$compiler" --experimental-wasm-lowering unsupported -o shared/unsupported_float.js "$source_root/jscomp/wasm/entry/test/unsupported_float.ml") 2>"$work/unsupported.stderr"; then
  printf 'unsupported float source unexpectedly compiled to Wasm\n' >&2
  exit 1
fi
grep -F 'Wasm lowering for Unsupported_float: floating-point values are not in the bounded integer/GC slice' "$work/unsupported.stderr"
if find "$work/unsupported" -type f -name '*.wasm' -o -name '*.cmw' | grep -q .; then
  printf 'failed unsupported lowering produced an artifact\n' >&2
  exit 1
fi
mkdir "$work/off"
(cd "$work" && "$compiler" -o off/default.js "$source_root/jscomp/wasm/entry/test/minimal.ml")
if find "$work/off" -type f \( -name '*.wasm' -o -name '*.cmw' \) | grep -q .; then
  printf 'default compilation unexpectedly emitted Wasm/CWM artifacts\n' >&2
  exit 1
fi

mkdir -p "$work/capture-mode/wasm-lowering-directory:probe"
(cd "$work" && "$compiler" --experimental-wasm-lambda-capture capture-mode/wasm-lowering-directory:probe \
  -o capture-mode/minimal.js "$source_root/jscomp/wasm/entry/test/minimal.ml")
test -f "$work/capture-mode/wasm-lowering-directory:probe/Minimal.lambda-capture"
if find "$work/capture-mode" -type f \( -name '*.wasm' -o -name '*.cmw' \) | grep -q .; then
  printf 'capture directory selected Wasm lowering unexpectedly\n' >&2
  exit 1
fi

if (cd "$work" && "$compiler" --experimental-wasm-lambda-capture capture-mode \
  --experimental-wasm-lowering unsupported -o shared/conflict.js \
  "$source_root/jscomp/wasm/entry/test/minimal.ml") 2>"$work/conflict.stderr"; then
  printf 'capture and lowering unexpectedly ran together\n' >&2
  exit 1
fi
tr -s '[:space:]' ' ' < "$work/conflict.stderr" | grep -F 'separate invocations'
printf 'PRIVATE-WASM-SOURCE-VALIDATION-OK\n'

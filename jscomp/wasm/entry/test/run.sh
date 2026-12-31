#!/usr/bin/env bash
set -euo pipefail
source_root="${DUNE_SOURCEROOT:-$(pwd -P)}"
test -d "$source_root/jscomp/wasm/entry/test"
build_root="${MELANGE_WASM_BUILD_ROOT:-${INSIDE_DUNE:-}}"
if [ -z "$build_root" ]; then
  if [ -x "$source_root/bin/melc.exe" ]; then
    build_root="$source_root"
  else
    build_root="$source_root/_build/default"
  fi
fi
build_root="$(cd "$build_root" && pwd -P)"
compiler="$build_root/bin/melc.exe"
runtime_package="$build_root/runtime-export/x/node_modules/melange.js"
if [ ! -r "$runtime_package/curry.js" ]; then
  runtime_package="$source_root/node_modules/melange.js"
fi
test -r "$runtime_package/curry.js"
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
for unit in minimal boundary_min closure_ref_capture closure_min cyclic_data_min locals_min array_min eh_min tail_min tail_bool_min init_fail; do
  case "$unit" in
    minimal) module_name=Minimal ;;
    boundary_min) module_name=Boundary_min ;;
    closure_ref_capture) module_name=Closure_ref_capture ;;
    closure_min) module_name=Closure_min ;;
    cyclic_data_min) module_name=Cyclic_data_min ;;
    locals_min) module_name=Locals_min ;;
    array_min) module_name=Array_min ;;
    eh_min) module_name=Eh_min ;;
    tail_min) module_name=Tail_min ;;
    tail_bool_min) module_name=Tail_bool_min ;;
    init_fail) module_name=Init_fail ;;
  esac
  (cd "$work" && "$compiler" --experimental-wasm-lowering units -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  args=()
  case "$unit" in
    minimal) args=(40 42) ;;
    boundary_min) args=(_ _ 42 42 1 1073709056 _ _ 1 1) ;;
    closure_ref_capture) args=(_ _ 0 1 1) ;;
    closure_min) args=(_ _ 5) ;;
    cyclic_data_min) args=(_ 0 1 5 1) ;;
    locals_min) args=(_ _ _ 23 11 6 4) ;;
    array_min) args=(_ 1 5 10 3) ;;
    eh_min) args=(_ _ 1 _ _ 1) ;;
    tail_min) args=(_ 0) ;;
    tail_bool_min) args=(_ _ 0 1 0 1 _ _ 0 0 0 1 1 1) ;;
    init_fail)
      "$node_bin" --no-warnings jscomp/wasm/entry/test/acceptance_init_failure.mjs "$work/units/$module_name.wasm"
      "$bun_bin" jscomp/wasm/entry/test/acceptance_init_failure.mjs "$work/units/$module_name.wasm"
      continue ;;
  esac
  "$node_bin" --no-warnings jscomp/wasm/entry/test/acceptance_single.mjs "$work/units/$module_name.wasm" "${args[@]}"
  "$bun_bin" jscomp/wasm/entry/test/acceptance_single.mjs "$work/units/$module_name.wasm" "${args[@]}"
done

# Known bounded-runtime limitation, observed directly: an invalid dynamic
# division/index traps in the host; it does not enter the source wildcard
# handler (which would evaluate to 42 under the JS backend). These are not
# claimed to implement OCaml's Division_by_zero/Invalid_argument behavior.
# Ordinary JS/CMJ output still must remain byte-identical when lowering is on.
for unit in closure_ref_capture trap_div_min trap_array_min; do
  (cd "$work" && "$compiler" -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cp "$work/shared/$unit.js" "$work/shared/$unit.cmj" "$work/baseline/"
  (cd "$work" && "$compiler" --experimental-wasm-lowering units -o "shared/$unit.js" "$source_root/jscomp/wasm/entry/test/$unit.ml")
  cmp "$work/baseline/$unit.js" "$work/shared/$unit.js"
  cmp "$work/baseline/$unit.cmj" "$work/shared/$unit.cmj"
done
for host in "$node_bin" "$bun_bin"; do
  "$host" --no-warnings jscomp/wasm/entry/test/expect_bounded_trap.mjs "$work/units/Trap_div_min.wasm" Trap_div_min
  "$host" --no-warnings jscomp/wasm/entry/test/expect_bounded_trap.mjs "$work/units/Trap_array_min.wasm" Trap_array_min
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
mkdir "$work/unsupported-capture"
(cd "$work" && "$compiler" --experimental-wasm-lambda-capture unsupported-capture -o shared/unsupported_switch_capture.js "$source_root/jscomp/wasm/entry/test/unsupported_switch.ml")
grep -F '(switch' "$work/unsupported-capture/Unsupported_switch_capture.lambda-capture"
grep -F '1999999992' "$work/unsupported-capture/Unsupported_switch_capture.lambda-capture"
grep -F '2000000000' "$work/unsupported-capture/Unsupported_switch_capture.lambda-capture"
if (cd "$work" && "$compiler" --experimental-wasm-lowering unsupported -o shared/unsupported_switch.js "$source_root/jscomp/wasm/entry/test/unsupported_switch.ml") 2>"$work/unsupported_switch.stderr"; then
  printf 'out-of-range switch literal unexpectedly compiled to Wasm\n' >&2
  exit 1
fi
grep -F 'OCaml integer constant 1999999992 is outside signed-i31' "$work/unsupported_switch.stderr"
if find "$work/unsupported" -type f \( -name '*.wasm' -o -name '*.cmw' \) | grep -q .; then
  printf 'failed out-of-range switch lowering produced an artifact\n' >&2
  exit 1
fi
mkdir "$work/ref-capture"
(cd "$work" && "$compiler" --experimental-wasm-lambda-capture ref-capture -o shared/closure_ref_capture.js "$source_root/jscomp/wasm/entry/test/closure_ref_capture.ml")
# The simplified frontend uses an explicit mutable block for an ordinary ref;
# it is distinct from a direct Lambda Lmutlet local, which remains fail-closed.
grep -F '= (makemutable 0[contents] (int) 0)' "$work/ref-capture/Closure_ref_capture.lambda-capture"
if grep -F 'letmut' "$work/ref-capture/Closure_ref_capture.lambda-capture"; then
  printf 'boxed ref capture unexpectedly changed frontend cell representation\n' >&2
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

# Independent real-source higher-order/curried tests. Every clamped-private-
# root rejection is reported to the caller, never converted into a JS-only pass.
export MELANGELIB="$build_root/jscomp/stdlib/.stdlib.objs/melange"
bash "$source_root/jscomp/wasm/entry/test/run_function_rejections.sh" \
  "$work/rejections" "$compiler" "$source_root" "$runtime_package"
printf 'PRIVATE-WASM-FUNCTION-REJECTIONS-OK\n'
export NODE_PATH="$(dirname "$runtime_package")${NODE_PATH:+:$NODE_PATH}"
for name in Z_function_provider A_function_consumer; do
  dependency_dir=""
  if [ "$name" = A_function_consumer ]; then
    dependency_dir="$work/limits/Z_function_provider/js"
  fi
  bash "$source_root/jscomp/wasm/entry/test/run_function_rejections.sh" \
    "$work/limits/$name" "$compiler" "$source_root" "$runtime_package" \
    "$source_root/test/blackbox-tests/wasm-derived.t/$name.ml" "$name" "$dependency_dir"
done
mkdir -p "$work/limits/javascript"
for name in Z_function_provider A_function_consumer; do
  "$compiler" -I "$work/limits/javascript" \
    "$source_root/test/blackbox-tests/wasm-derived.t/$name.ml" \
    -o "$work/limits/javascript/$name.js"
done
for runtime in node bun; do
  runner=("$runtime")
  if [ "$runtime" = bun ]; then runner=(bun --bun); fi
  "${runner[@]}" "$source_root/test/blackbox-tests/wasm-derived.t/function_js_assert.mjs" \
    "$work/limits/javascript" "$runtime"
done
printf 'PRIVATE-WASM-OVERSIZED-ROOT-REJECTIONS-OK\n'
INTEGRATION_OUTPUT_DIR="$work" bash "$source_root/jscomp/wasm/entry/test/run_function_acceptance.sh" \
  "$compiler" "$source_root" "$build_root"
for runtime in node bun; do
  runner=("$runtime")
  if [ "$runtime" = bun ]; then runner=(bun --bun); fi
  "${runner[@]}" "$source_root/jscomp/wasm/entry/test/function_reference.cjs" \
    "$work/functions/captures/function_effects/work/out" \
    "$work/functions/captures/function_prefix/work/out" \
    "$work/functions/captures/function_over/work/out"
done
printf 'PRIVATE-WASM-FUNCTION-JAVASCRIPT-REFERENCE-OK\n'

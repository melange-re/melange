#!/usr/bin/env bash
# All negative sources remain valid ordinary JavaScript/CMJ compiler inputs.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
ROOT="${3:-$(cd "$SCRIPT_DIR/../../../.." && pwd -P)}"
CC="${2:-$ROOT/_build/default/bin/melc.exe}"
RUNTIME_PACKAGE="${4:-$ROOT/node_modules/melange.js}"
WORK="${1:?pass an empty output directory}"
test ! -e "$WORK"
mkdir -p "$WORK/js" "$WORK/capture" "$WORK/node_modules"
POSITIVE_SOURCE="${5:-}"
POSITIVE_MODULE="${6:-}"
DEPENDENCY_DIR="${7:-}"
ln -s "$RUNTIME_PACKAGE" "$WORK/node_modules/melange.js"
export NODE_PATH="$WORK/node_modules${NODE_PATH:+:$NODE_PATH}"
: >"$WORK/rejections.txt"
if [ -n "$POSITIVE_SOURCE" ]; then
  test -n "$POSITIVE_MODULE"
  includes=(-I "$WORK/js")
  if [ -n "$DEPENDENCY_DIR" ]; then includes+=(-I "$DEPENDENCY_DIR"); fi
  "$CC" "${includes[@]}" "$POSITIVE_SOURCE" -o "$WORK/js/$POSITIVE_MODULE.js"
  cp "$WORK/js/$POSITIVE_MODULE.js" "$WORK/js/$POSITIVE_MODULE.before.js"
  cp "$WORK/js/$POSITIVE_MODULE.cmj" "$WORK/js/$POSITIVE_MODULE.before.cmj"
  mkdir "$WORK/capture/lambda"
  "$CC" "${includes[@]}" --experimental-wasm-lambda-capture "$WORK/capture/lambda" \
    "$POSITIVE_SOURCE" -o "$WORK/js/$POSITIVE_MODULE.js"
  cmp "$WORK/js/$POSITIVE_MODULE.before.js" "$WORK/js/$POSITIVE_MODULE.js"
  cmp "$WORK/js/$POSITIVE_MODULE.before.cmj" "$WORK/js/$POSITIVE_MODULE.cmj"
  mkdir "$WORK/capture/too-many-roots"
  if "$CC" "${includes[@]}" --experimental-wasm-lowering "$WORK/capture/too-many-roots" \
    "$POSITIVE_SOURCE" -o "$WORK/js/$POSITIVE_MODULE.js" \
    >"$WORK/too-many-roots.stdout" 2>"$WORK/too-many-roots.stderr"; then
    printf 'FAIL: expected >16 root rejection for %s\n' "$POSITIVE_MODULE" >&2
    exit 1
  else
    status=$?
  fi
  test "$status" -ne 0
  grep -F 'module root size exceeds the private 16-field representation' "$WORK/too-many-roots.stderr"
  if find "$WORK/capture/too-many-roots" -type f \( -name '*.cmw' -o -name '*.wasm' \) -print -quit | grep -q .; then
    printf 'FAIL: root rejection emitted an artifact for %s\n' "$POSITIVE_MODULE" >&2
    exit 1
  fi
  printf 'POSITIVE_ROOT_REJECTION module=%s exit=%s unchanged_js_cmj=true\n' "$POSITIVE_MODULE" "$status"
  exit 0
fi
for name in unsupported_provider17 unsupported_arity17 unsupported_total17_alias unsupported_consumer17 unsupported_opaque_apply unsupported_projected_opaque_apply unsupported_projected_float_opaque_apply unsupported_computed_opaque_apply unsupported_branch_opaque_apply unsupported_catch_opaque_apply unsupported_structured_tuple unsupported_structured_record unsupported_structured_record_layout unsupported_structured_list unsupported_structured_branch unsupported_structured_mutation unsupported_structured_mutable_record unsupported_structured_array_mutation unsupported_structured_safe_array_cast unsupported_structured_safe_record_cast unsupported_structured_safe_ref_alias unsupported_structured_safe_array_alias unsupported_structured_tuple_safe_alias unsupported_structured_branch_pair_erasure unsupported_structured_branch_raw_erasure unsupported_structured_parameter_record_cast unsupported_structured_parameter_array_cast unsupported_structured_parameter_ref_cast unsupported_structured_identity_record_cast unsupported_structured_return_array_cast unsupported_structured_return_record_cast unsupported_result_primitive unsupported_result_apply unsupported_higher_order_branch unsupported_unknown_apply unsupported_optional unsupported_labelled; do
  "$CC" -I "$WORK/js" "$ROOT/jscomp/wasm/entry/test/$name.ml" -o "$WORK/js/$name.js" >"$WORK/$name.js.stdout" 2>"$WORK/$name.js.stderr"
  cp "$WORK/js/$name.js" "$WORK/js/$name.before.js"
  cp "$WORK/js/$name.cmj" "$WORK/js/$name.before.cmj"
done
for runtime in node bun; do
  runner=("$runtime")
  if [ "$runtime" = bun ]; then runner=(bun --bun); fi
  "${runner[@]}" "$ROOT/jscomp/wasm/entry/test/unsupported_function_js.cjs" \
    "$WORK/js/unsupported_arity17.js" >>"$WORK/rejections.txt"
done
for name in unsupported_provider17 unsupported_arity17 unsupported_total17_alias unsupported_consumer17 unsupported_opaque_apply unsupported_projected_opaque_apply unsupported_projected_float_opaque_apply unsupported_computed_opaque_apply unsupported_branch_opaque_apply unsupported_catch_opaque_apply unsupported_structured_tuple unsupported_structured_record unsupported_structured_record_layout unsupported_structured_list unsupported_structured_branch unsupported_structured_mutation unsupported_structured_mutable_record unsupported_structured_array_mutation unsupported_structured_safe_array_cast unsupported_structured_safe_record_cast unsupported_structured_safe_ref_alias unsupported_structured_safe_array_alias unsupported_structured_tuple_safe_alias unsupported_structured_branch_pair_erasure unsupported_structured_branch_raw_erasure unsupported_structured_parameter_record_cast unsupported_structured_parameter_array_cast unsupported_structured_parameter_ref_cast unsupported_structured_identity_record_cast unsupported_structured_return_array_cast unsupported_structured_return_record_cast unsupported_result_primitive unsupported_result_apply unsupported_higher_order_branch unsupported_unknown_apply unsupported_optional unsupported_labelled; do
  mkdir -p "$WORK/capture/$name"
  if "$CC" -I "$WORK/js" --experimental-wasm-lowering "$WORK/capture/$name" \
    "$ROOT/jscomp/wasm/entry/test/$name.ml" -o "$WORK/js/$name.js" \
    >"$WORK/$name.capture.stdout" 2>"$WORK/$name.stderr"; then
    printf 'FAIL: expected checked Wasm rejection for %s\n' "$name" >&2
    exit 1
  else
    status=$?
  fi
  if [ "$status" -eq 0 ] || [ ! -s "$WORK/$name.stderr" ]; then
    printf 'FAIL: required negative diagnostic missing for %s\n' "$name" >&2
    exit 1
  fi
  if find "$WORK/capture/$name" -type f \( -name '*.cmw' -o -name '*.wasm' \) -print -quit | grep -q .; then
    printf 'FAIL: rejected %s emitted source artifacts\n' "$name" >&2
    exit 1
  fi
  case "$name" in
    unsupported_provider17|unsupported_arity17|unsupported_total17_alias|unsupported_consumer17)
      diagnostic='export arrow exceeds 16' ;;
    unsupported_opaque_apply|unsupported_projected_opaque_apply|unsupported_projected_float_opaque_apply)
      diagnostic='opaque non-function source cannot establish a callable value: opaque_function' ;;
    unsupported_computed_opaque_apply)
      diagnostic='unknown or non-callable source cannot establish a callable value: opaque_function' ;;
    unsupported_branch_opaque_apply|unsupported_catch_opaque_apply)
      diagnostic='control-flow alternatives disagree on callable provenance' ;;
    unsupported_result_primitive|unsupported_result_apply)
      diagnostic='function result does not establish its residual CMI/source arrow' ;;
    unsupported_structured_tuple|unsupported_structured_record|unsupported_structured_record_layout|unsupported_structured_mutable_record)
      diagnostic='structured binding does not establish its callable provenance' ;;
    unsupported_structured_mutation|unsupported_structured_array_mutation|unsupported_structured_safe_array_cast|unsupported_structured_safe_record_cast|unsupported_structured_safe_ref_alias|unsupported_structured_safe_array_alias|unsupported_structured_tuple_safe_alias|unsupported_structured_branch_pair_erasure|unsupported_structured_branch_raw_erasure)
      diagnostic='mutation of a callable-containing container is outside the typed call subset' ;;
    unsupported_structured_parameter_record_cast|unsupported_structured_parameter_array_cast|unsupported_structured_parameter_ref_cast|unsupported_structured_identity_record_cast)
      diagnostic='application argument erases callable provenance at a non-callable parameter boundary' ;;
    unsupported_structured_return_array_cast|unsupported_structured_return_record_cast)
      diagnostic='mutation of a callable-containing container is outside the typed call subset' ;;
    unsupported_structured_list)
      diagnostic='structured list does not establish its callable provenance' ;;
    unsupported_structured_branch)
      diagnostic='control-flow alternatives disagree on callable provenance' ;;
    unsupported_higher_order_branch)
      diagnostic='application argument has no callable provenance after substitution' ;;
    unsupported_unknown_apply)
      diagnostic='external/FFI primitive is not in the portable core: unknown_ml_closure' ;;
    unsupported_optional|unsupported_labelled)
      diagnostic='labelled/optional arrows are outside the typed call subset' ;;
    *)
      printf 'FAIL: no required diagnostic registered for %s\n' "$name" >&2
      exit 1 ;;
  esac
  grep -F "$diagnostic" "$WORK/$name.stderr"
  cmp "$WORK/js/$name.js" "$WORK/js/$name.before.js"
  cmp "$WORK/js/$name.cmj" "$WORK/js/$name.before.cmj"
  printf 'name=%s capture_exit=%s unchanged_js_cmj=true diagnostic=' "$name" "$status" >>"$WORK/rejections.txt"
  tr '\n' ' ' <"$WORK/$name.stderr" >>"$WORK/rejections.txt"
  printf '\n' >>"$WORK/rejections.txt"
done
printf '\nNormal JS validates all sources; every commanded Wasm lowering rejects.\n' >>"$WORK/rejections.txt"

#!/usr/bin/env bash
# All negative sources remain valid ordinary JavaScript/CMJ compiler inputs.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
ROOT="${3:-$(cd "$SCRIPT_DIR/../../../.." && pwd -P)}"
CC="${2:-$ROOT/_build/default/bin/melc.exe}"
RUNTIME_PACKAGE="${4:-$ROOT/node_modules/melange.js}"
WORK="${1:?pass an empty output directory}"
mkdir -p "$WORK/js" "$WORK/capture" "$WORK/node_modules"
ln -s "$RUNTIME_PACKAGE" "$WORK/node_modules/melange.js"
export NODE_PATH="$WORK/node_modules${NODE_PATH:+:$NODE_PATH}"
: >"$WORK/rejections.txt"
"$CC" -I "$WORK/js" "$ROOT/jscomp/wasm/entry/test/unsupported_provider17.ml" -o "$WORK/js/Unsupported_provider17.js"
for name in unsupported_arity17 unsupported_total17_alias unsupported_consumer17 unsupported_opaque_apply unsupported_unknown_apply unsupported_optional unsupported_labelled; do
  "$CC" -I "$WORK/js" "$ROOT/jscomp/wasm/entry/test/$name.ml" -o "$WORK/js/$name.js" >"$WORK/$name.js.stdout" 2>"$WORK/$name.js.stderr"
done
for runtime in node bun; do
  runner=("$runtime")
  if [ "$runtime" = bun ]; then runner=(bun --bun); fi
  "${runner[@]}" "$ROOT/jscomp/wasm/entry/test/unsupported_function_js.cjs" \
    "$WORK/js/unsupported_arity17.js" >>"$WORK/rejections.txt"
done
for name in unsupported_arity17 unsupported_total17_alias unsupported_consumer17 unsupported_opaque_apply unsupported_unknown_apply unsupported_optional unsupported_labelled; do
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
  printf 'name=%s capture_exit=%s diagnostic=' "$name" "$status" >>"$WORK/rejections.txt"
  tr '\n' ' ' <"$WORK/$name.stderr" >>"$WORK/rejections.txt"
  printf '\n' >>"$WORK/rejections.txt"
done
printf '\nNormal JS validates all sources; every commanded Wasm lowering rejects.\n' >>"$WORK/rejections.txt"

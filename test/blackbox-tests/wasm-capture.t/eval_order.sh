#!/usr/bin/env bash
# Reusable unchanged-baseline measurement; Dune invokes this from run.t.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
cc="${1:-$root/_build/default/bin/melc.exe}"
work="${2:-$PWD/eval-order-baseline}"
mkdir -p "$work/default/out" "$work/captured/out" "$work/captured/capture"
cp "$root/test/blackbox-tests/wasm-capture.t/eval_order.ml" "$work/default/eval_order.ml"
cp "$root/test/blackbox-tests/wasm-capture.t/eval_order.ml" "$work/captured/eval_order.ml"
for mode in default captured; do
  (
    cd "$work/$mode"
    capture=()
    if [ "$mode" = captured ]; then
      capture=(--experimental-wasm-lambda-capture capture)
    fi
    "$cc" -w -a -I out "${capture[@]}" -o out/eval_order.js eval_order.ml
    sha256sum eval_order.ml out/eval_order.js out/eval_order.cmj > before.sha256
    cat before.sha256
  )
done
cmp "$work/default/out/eval_order.js" "$work/captured/out/eval_order.js"
cmp "$work/default/out/eval_order.cmj" "$work/captured/out/eval_order.cmj"
mkdir -p "$work/node_modules"
ln -s "$root/node_modules/melange.js" "$work/node_modules/melange.js"
export NODE_PATH="$work/node_modules${NODE_PATH:+:$NODE_PATH}"
printf '%s\n' 'EVAL-ORDER-DEFAULT-AND-CAPTURED-JS/CMJ-IDENTICAL'
grep -E -A1 'unit_target.*=|unit_result.*=|zero_concept_is_a_constant.*=' \
  "$work/captured/capture/Eval_order.lambda-capture"
node "$root/test/blackbox-tests/wasm-capture.t/eval_order_assert.cjs" "$work/default/out/eval_order.js"
bun --bun "$root/test/blackbox-tests/wasm-capture.t/eval_order_assert.cjs" "$work/default/out/eval_order.js" bun

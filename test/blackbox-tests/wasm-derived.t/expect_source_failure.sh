#!/usr/bin/env bash
set -u
expected=$1
log=$2
shift 2
if "$@" >"$log" 2>&1; then
  printf 'negative command unexpectedly succeeded: %s\n' "$*" >&2
  cat "$log" >&2
  exit 1
fi
if ! grep -F "$expected" "$log" >/dev/null; then
  printf 'negative rejection lacked %s\n' "$expected" >&2
  cat "$log" >&2
  exit 1
fi
printf 'TARGETED-REJECTION: %s\n' "$expected"

#!/usr/bin/env bash
# Exercise the actual exit handler with a refresh worker that has already exited.
set -eu
cd "$(dirname "$0")/.."
trap_line=$(grep -F "trap 'kill " install.sh)
for status in 0 17; do
    got=0
    bash -euc '
        PROGRESS=/dev/null; LOG=example; A= R=
        (exit 1) & KEEPALIVE=$!
        wait "$KEEPALIVE" || true
        eval "$1"
        exit "$2"
    ' _ "$trap_line" "$status" >/dev/null || got=$?
    [[ $got == "$status" ]] || { echo "  FAIL  returned $got instead of $status"; exit 1; }
    echo "  PASS  preserves status $status after early refresh exit"
done

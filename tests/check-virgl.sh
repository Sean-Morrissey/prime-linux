#!/usr/bin/env bash
# No real VM or GPU required. Test only software readbacks and fail-closed paths.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME=$work
gcc -Wall -Wextra -Werror tests/vm/virgl-probe.c -o "$work/probe" -lEGL -lGLESv2 -lgbm
printf '\n' | "$work/probe" software --hold > "$work/result"
grep -Fxq 'PASS new context' "$work/result"
echo 'PASS software context reads both colors'
grep -Fxq 'PASS retained context' "$work/result"
echo 'PASS retained software context reads the reverse sequence'
rc=0
"$work/probe" software --hold </dev/null > "$work/result" || rc=$?
test "$rc" = 1 && ! grep -Fq 'PASS retained' "$work/result" || exit 1
echo 'PASS missing wake signal fails'
rc=0
PRIME_VM_RENDER_NODE="$work/missing" "$work/probe" virgl 2>"$work/error" || rc=$?
test "$rc" = 1
grep -Fq 'Cannot open guest render node' "$work/error"
echo 'PASS no implicit software success for missing VirGL'
rc=0
"$work/probe" software --invalid 2>/dev/null || rc=$?
test "$rc" = 2
echo 'PASS bad probe arguments rejected'
printf '#!/bin/sh\necho none\n' > "$work/systemd-detect-virt"
chmod +x "$work/systemd-detect-virt"
if PATH="$work:$PATH" tests/vm/split-virtio.sh touch "$work/run" 2>"$work/error"; then exit 1; fi
grep -Fq 'Requires a KVM guest' "$work/error"
test ! -e "$work/run"
echo 'PASS split display wrapper refuses non-KVM systems'

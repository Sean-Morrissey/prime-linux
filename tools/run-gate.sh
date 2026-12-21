#!/usr/bin/env bash
# The release gate: every suite in docs/audits/phase1-close/tests.tsv for the gate
# groups, each in a throwaway HOME, plus the release checks that need the real
# environment: the personal-info scan (must not skip) and the clean install in a
# throwaway container (needs docker; nothing touches this machine).
#
#   tools/run-gate.sh          from the repo root; exits non-zero on any failure
set -eu
umask 022
cd "$(dirname "$0")/.."
manifest="$PWD/docs/audits/phase1-close/tests.tsv"
groups=(phase2-gate rc5-supplement rc7-supplement release-gate phase-a rc3 core)
logs=$(mktemp -d /tmp/prime-gate.XXXX)
printf "Evidence in %s\n" "$logs"
git rev-parse HEAD
failed=0
# the author's patterns live outside the repo; the scan must use them, never skip
patterns="${PRIME_AUTHOR_PATTERNS:-$HOME/.config/prime/author-patterns.json}"
run_prime_suite() {
  local suite="$1" runner=bash sandbox log rc
  sandbox=$(mktemp -d "$logs/home.XXXXXXXX")
  log="$logs/${suite##*/}.log"
  if [[ $suite == *.py ]]; then runner=python3; fi
  case $suite in
    tests/install-in-container.sh|tests/packs-in-container.sh|tests/recovery-in-container.sh)   # docker, not a sandboxed HOME; ~10 min on a cold cache
      if command -v docker >/dev/null && timeout 2700 bash "$suite" >"$log" 2>&1 </dev/null
      then rc=0; else rc=$?; failed=1; fi ;;
    *)
      if env -i PATH=/usr/bin:/bin HOME="$sandbox" XDG_RUNTIME_DIR="$sandbox" \
        USER=test LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 GDK_BACKEND=x11 \
        GSK_RENDERER=cairo GSETTINGS_BACKEND=memory \
        ${PRIME_AUTHOR_RE:+PRIME_AUTHOR_RE="$PRIME_AUTHOR_RE"} PRIME_AUTHOR_PATTERNS="$patterns" \
        timeout 180 "$runner" "$suite" >"$log" 2>&1 </dev/null
      then rc=0; else rc=$?; failed=1; fi
      if grep -q "^  SKIP  author" "$log"; then echo "$suite skipped the author scan"; rc=1; failed=1; fi ;;
  esac
  printf "%s exit=%s log=%s\n" "$suite" "$rc" "$log"
}
for group in "${groups[@]}"; do
  count=0
  while IFS=$'\t' read -r label suite _; do
    [[ $label == "$group" ]] || continue
    run_prime_suite "$suite"
    count=$((count + 1))
  done < "$manifest"
  case $group in phase2-gate) expected=42 ;; rc5-supplement) expected=14 ;; rc7-supplement) expected=3 ;; release-gate) expected=2 ;; phase-a) expected=10 ;; rc3) expected=7 ;; core) expected=1 ;; esac
  if (( count != expected )); then echo "Incomplete group $group ($count of $expected)"; failed=1; fi
done
echo "gate failed=$failed"
exit $failed

#!/usr/bin/env bash
# The release gate: every suite in docs/audits/phase1-close/tests.tsv for the gate
# groups, each in a throwaway HOME, plus the release checks that need the real
# environment: the personal-info scans (must not skip) and the docker suites (a
# clean install, packs, recovery, the add-on lifecycle and the Core matrix in
# throwaway containers; nothing touches this machine). Without docker those fail.
#
#   tools/run-gate.sh                    from the repo root; exits non-zero on any failure
#   tools/run-gate.sh tests/x.sh ...     only these suites, run exactly the same way
#                                        (no group counts: never evidence for a release)
#   PRIME_LEGACY_BASE_REPO=<clone> ...   also run the three v2026.10.0 recovery scenarios
#                                        (a clone of the archived history with that tag)
#
# Evidence goes to a fresh /tmp/prime-gate.XXXX: one log per suite and summary.tsv
# (suite, exit, pass, fail, skip, seconds; counts by tools/gate-log-counts.py).
set -eu
umask 022
cd "$(dirname "$0")/.."
manifest="$PWD/docs/audits/phase1-close/tests.tsv"
groups=(phase2-gate rc5-supplement rc7-supplement release-gate phase-a rc3 core rc6 rc6-backfill)
expected_count() {
  case $1 in
    phase2-gate) echo 42 ;; rc5-supplement) echo 14 ;; rc7-supplement) echo 3 ;; release-gate) echo 2 ;;
    phase-a) echo 10 ;; rc3) echo 7 ;; core) echo 1 ;; rc6) echo 10 ;; rc6-backfill) echo 12 ;;
  esac
}
logs=$(mktemp -d /tmp/prime-gate.XXXX)
summary="$logs/summary.tsv"
printf 'suite\texit\tpass\tfail\tskip\tseconds\n' > "$summary"
printf "Evidence in %s\n" "$logs"
git rev-parse HEAD
failed=0 suites=0 failed_suites=() skipped_suites=()
# the author's patterns live outside the repo; the scans must use them, never skip
patterns="${PRIME_AUTHOR_PATTERNS:-$HOME/.config/prime/author-patterns.json}"
run_prime_suite() {
  local suite="$1" runner=bash sandbox log rc start limit=180 counts
  sandbox=$(mktemp -d "$logs/home.XXXXXXXX")
  log="$logs/${suite##*/}.log"
  # the same suite twice in one run (check-portable.sh) keeps both logs
  [[ -e $log ]] && log="$logs/${suite##*/}.$suites.log"
  if [[ $suite == *.py ]]; then runner=python3; fi
  # Welcome at six sizes and scales, with real key presses in Xvfb: ~95 s idle,
  # so 180 s leaves no margin on a loaded machine
  [[ $suite == tests/check-welcome-narrow.sh ]] && limit=420
  # builds every artifact twice, then runs the packaged Core from the archive
  [[ $suite == tests/check-release-artifacts.sh ]] && limit=600
  start=$(date +%s)
  case $suite in
    # docker, not a sandboxed HOME; ~10 min each on a cold cache. No docker is a failure.
    tests/install-in-container.sh|tests/packs-in-container.sh|tests/recovery-in-container.sh|\
    tests/addons-in-container.sh|tests/core-matrix-in-container.sh)
      if ! command -v docker >/dev/null; then
        echo "FAIL  docker is not installed: $suite needs it" >"$log"; rc=1; failed=1
      elif env ${PRIME_LEGACY_BASE_REPO:+PRIME_LEGACY_BASE_REPO="$PRIME_LEGACY_BASE_REPO"} \
          timeout 2700 bash "$suite" >"$log" 2>&1 </dev/null
      then rc=0; else rc=$?; failed=1; fi ;;
    *)
      if env -i PATH=/usr/bin:/bin HOME="$sandbox" XDG_RUNTIME_DIR="$sandbox" \
        USER=test LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 GDK_BACKEND=x11 \
        GSK_RENDERER=cairo GSETTINGS_BACKEND=memory \
        ${PRIME_AUTHOR_RE:+PRIME_AUTHOR_RE="$PRIME_AUTHOR_RE"} PRIME_AUTHOR_PATTERNS="$patterns" \
        timeout "$limit" "$runner" "$suite" >"$log" 2>&1 </dev/null
      then rc=0; else rc=$?; failed=1; fi
      if grep -q "^  SKIP  author" "$log"; then echo "$suite skipped the author scan"; rc=1; failed=1; fi ;;
  esac
  suites=$((suites + 1))
  counts=$(python3 tools/gate-log-counts.py "$log")
  printf '%s\t%s\t%s\t%s\n' "$suite" "$rc" "$counts" "$(( $(date +%s) - start ))" >> "$summary"
  (( rc == 0 )) || failed_suites+=("$suite")
  [[ ${counts##*$'\t'} == 0 ]] || skipped_suites+=("$suite (${counts##*$'\t'})")
  printf "%s exit=%s log=%s\n" "$suite" "$rc" "$log"
}
if (( $# )); then
  for suite in "$@"; do run_prime_suite "$suite"; done
  echo "Only the named suites ran: this is not a gate result."
else
  for group in "${groups[@]}"; do
    count=0
    while IFS=$'\t' read -r label suite _; do
      [[ $label == "$group" ]] || continue
      run_prime_suite "$suite"
      count=$((count + 1))
    done < "$manifest"
    expected=$(expected_count "$group")
    if (( count != expected )); then echo "Incomplete group $group ($count of $expected)"; failed=1; fi
  done
fi
echo
echo "Summary ($summary)"
echo "  suites run: $suites"
echo "  failed: ${#failed_suites[@]}${failed_suites[*]:+ — ${failed_suites[*]}}"
echo "  suites with SKIP lines: ${#skipped_suites[@]}${skipped_suites[*]:+ — ${skipped_suites[*]}}"
echo "  (a skip is not a pass: read each skipped suite's log)"
recovery="$logs/recovery-in-container.sh.log"
if [[ -e $recovery ]]; then
  # only the rehearsal that starts from v2026.10.0 counts; the one from the current
  # release prints SKIP for those three scenarios either way
  legacy=$(awk '/^== recovery rehearsal from / { on = ($0 ~ /from v2026\.10\.0/) } on' "$recovery")
  if grep -q '^SKIP' <<<"$legacy"; then
    echo "  v2026.10.0 recovery scenarios: SKIPPED (set PRIME_LEGACY_BASE_REPO to a clone with that tag)"
  elif grep -q '^\(PASS\|FAIL\)' <<<"$legacy"; then
    echo "  v2026.10.0 recovery scenarios: RAN ($(grep -c '^PASS' <<<"$legacy") passed, $(grep -c '^FAIL' <<<"$legacy") failed;" \
      "the SKIP lines in that log are the current-release rehearsal's)"
  else
    echo "  v2026.10.0 recovery scenarios: NOT REACHED (the recovery suite stopped earlier)"
  fi
fi
echo "gate failed=$failed"
exit $failed

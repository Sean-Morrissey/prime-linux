#!/usr/bin/env bash
# tests/check-gate-registry.sh — no test suite can be forgotten by the release gate.
# Every tests/check-*.sh and tests/check-*.py is either registered in a group that
# tools/run-gate.sh runs (docs/audits/phase1-close/tests.tsv) or listed, with the
# reason, in docs/RELEASE.md's "Suites not in the gate" table. A listed file must
# exist and must not also be in the gate; every gate suite must exist; and each
# group's row count matches the count run-gate.sh expects.
#   bash tests/check-gate-registry.sh
set -u
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
fail=0
pass() { echo "  PASS  $1"; }
bad() { echo "  FAIL  $1"; fail=$((fail + 1)); }
manifest=docs/audits/phase1-close/tests.tsv
# the groups and expected counts exactly as tools/run-gate.sh has them
mapfile -t groups < <(sed -n 's/^groups=(\(.*\))$/\1/p' tools/run-gate.sh | tr ' ' '\n' | grep .)
[ "${#groups[@]}" -gt 0 ] && pass "run-gate.sh runs ${#groups[@]} groups" || bad "no groups=(…) line in tools/run-gate.sh"
in_gate=$(awk -F'\t' -v g=" ${groups[*]} " 'index(g, " " $1 " ") { print $2 }' "$manifest" | sort -u)
not_in_gate=$(sed -n '/^### Suites not in the gate/,/^#/p' docs/RELEASE.md |
    sed -n 's/^| `\(tests\/[^`]*\)` |.*/\1/p' | sort -u)
[ -n "$not_in_gate" ] && pass "docs/RELEASE.md lists $(wc -l <<<"$not_in_gate") suites outside the gate" ||
    bad "docs/RELEASE.md has no \"Suites not in the gate\" table"

missing=""
for f in tests/check-*.sh tests/check-*.py; do
    grep -qxF "$f" <<<"$in_gate" || grep -qxF "$f" <<<"$not_in_gate" || missing+=" $f"
done
[ -z "$missing" ] && pass "every tests/check-* suite is in the gate or explained" ||
    bad "neither in a gate group nor in docs/RELEASE.md's table:$missing"

both=$(comm -12 <(echo "$in_gate") <(echo "$not_in_gate") | tr '\n' ' ')
[ -z "$both" ] && pass "no suite is both in the gate and listed outside it" || bad "in the gate and in the table: $both"

gone=""
while read -r f; do [ -z "$f" ] || [ -e "$f" ] || gone+=" $f"; done <<<"$in_gate
$not_in_gate"
[ -z "$gone" ] && pass "every registered or listed suite exists" || bad "registered or listed but missing:$gone"

for g in "${groups[@]}"; do
    rows=$(awk -F'\t' -v g="$g" '$1 == g' "$manifest" | wc -l)
    want=$(bash -c "$(sed -n '/^expected_count() {/,/^}/p' tools/run-gate.sh); expected_count $g")
    [ "$rows" = "$want" ] && pass "group $g: $rows suites, as run-gate.sh expects" ||
        bad "group $g has $rows rows in tests.tsv, run-gate.sh expects ${want:-nothing}"
done

# run-gate.sh's own self-checks: its summary helper counts every reporting style
counts=$(printf '  PASS  a\n✓ b\n  FAIL  c\n  SKIP  d\nRan 5 tests in 0.1s\n\nOK (skipped=1)\n3 passed, 1 failed\n' > "${TMPDIR:-/tmp}/gate-registry.$$" &&
    python3 tools/gate-log-counts.py "${TMPDIR:-/tmp}/gate-registry.$$"; rm -f "${TMPDIR:-/tmp}/gate-registry.$$")
[ "$counts" = $'4\t1\t1' ] && pass "gate-log-counts.py counts passes, failures and skips" ||
    bad "gate-log-counts.py gave '$counts' for 4 passes, 1 failure and 1 skip"
counts=$(printf 'Evidence in /tmp/x\nnot tested=4 pass=172 \n' > "${TMPDIR:-/tmp}/gate-registry.$$" &&
    python3 tools/gate-log-counts.py "${TMPDIR:-/tmp}/gate-registry.$$"; rm -f "${TMPDIR:-/tmp}/gate-registry.$$")
[ "$counts" = $'172\t0\t4' ] && pass "…and the Core matrix tally, with 'not tested' as skips" ||
    bad "gate-log-counts.py gave '$counts' for the matrix tally 'not tested=4 pass=172'"

echo; [ "$fail" = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $((fail > 0))

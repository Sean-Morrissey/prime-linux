#!/usr/bin/env python3
"""tools/gate-log-counts.py LOG — pass, fail and skip counts from one suite's log.

Prints one line: PASS<TAB>FAIL<TAB>SKIP. Used by tools/run-gate.sh for its
summary.tsv. The suites report in a few styles; each is counted the same way:

  PASS / FAIL / SKIP at the start of a line (optionally indented)
  ✓ / ✗ at the start of a line, colour codes allowed
  "N passed, M failed" or "N passed" totals (taken instead of the line count
  when larger, since some suites only print the total)
  Python unittest: "Ran N tests", "FAILED (failures=a, errors=b, skipped=c)",
  "OK (skipped=c)", and "... skipped" lines from verbose runs
  the Core matrix tally: "pass=N fail=N not tested=N pending integration=N"
  ("not tested" and "pending integration" count as skips)

The exit status of a suite decides pass or fail; these counts are evidence.
Skips are counted from every style, so a skip can never hide inside a pass.
"""
import re
import sys

ANSI = re.compile(r"\x1b\[[0-9;]*m")


def counts(text):
    lines = [ANSI.sub("", line) for line in text.splitlines()]
    marks = {"pass": 0, "fail": 0, "skip": 0}
    for line in lines:
        word = line.strip()
        if re.match(r"(PASS|✓|✔)(\s|$)", word):
            marks["pass"] += 1
        elif re.match(r"(FAIL|✗|✘)(\s|:|$)", word):
            marks["fail"] += 1
        elif re.match(r"SKIP(\s|:|$)", word):
            marks["skip"] += 1
        elif re.search(r"\.\.\. skipped\b", line):
            marks["skip"] += 1
    totals = {"pass": 0, "fail": 0}
    for line in lines:
        m = re.search(r"\b(\d+) passed(?:, (\d+) failed)?", line)
        if m:
            totals["pass"] = max(totals["pass"], int(m.group(1)))
            totals["fail"] = max(totals["fail"], int(m.group(2) or 0))
    ran = fails = skips = 0
    for line in lines:
        m = re.match(r"Ran (\d+) tests? in ", line)
        if m:
            ran += int(m.group(1))
        m = re.match(r"(OK|FAILED) \((.*)\)$", line.strip())
        if m:
            fields = dict(re.findall(r"(\w+)=(\d+)", m.group(2)))
            fails += int(fields.get("failures", 0)) + int(fields.get("errors", 0))
            skips += int(fields.get("skipped", 0))
    unittest_pass = max(ran - fails - skips, 0)
    tally = {"pass": 0, "fail": 0, "skip": 0}
    for line in lines:
        if re.fullmatch(r"((pass|fail|not tested|pending integration)=\d+ ?)+", line.strip()):
            for word, n in re.findall(r"(pass|fail|not tested|pending integration)=(\d+)", line):
                tally[word if word in ("pass", "fail") else "skip"] += int(n)
    passed = max(marks["pass"], totals["pass"], unittest_pass, tally["pass"])
    failed = max(marks["fail"], totals["fail"], fails, tally["fail"])
    # verbose unittest prints "... skipped" lines and the summary; don't count twice
    skipped = max(marks["skip"], skips, tally["skip"])
    return passed, failed, skipped


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: gate-log-counts.py LOG")
    with open(sys.argv[1], encoding="utf-8", errors="replace") as log:
        print("\t".join(map(str, counts(log.read()))))

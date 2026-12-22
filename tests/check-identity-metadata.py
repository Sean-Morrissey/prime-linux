#!/usr/bin/env python3
"""tests/check-identity-metadata.py — the people named in git history.

tests/check-portable.sh checks file contents. This checks the identities git
records next to them: commit author and committer, annotated tag tagger, and
Co-Authored-By / Signed-off-by trailers in commit and tag messages.

The rule: a first name alone is fine; a full name, a personal email address or
a family member's name never is. In practice every identity must be on
tools/approved-identities.txt, and, separately, no name (and no email outside an
approved identity) may match the author's private patterns.

Published and signed history cannot be changed, so only commits after the
baseline in tools/identity-baseline.txt are checked, plus annotated tags whose
target is one of those commits.

  check-identity-metadata.py             self-tests, then <baseline>..HEAD
  PRIME_IDENTITY_RANGE='A..B' ...        check another range instead
  check-identity-metadata.py --all       report (never fail) over all history
  check-identity-metadata.py --self-test self-tests only

Offending values are printed redacted (first two characters and the length),
so the log itself never repeats them.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ALLOWLIST = ROOT / "tools/approved-identities.txt"
BASELINE = ROOT / "tools/identity-baseline.txt"
TRAILER = re.compile(r"^[ \t]*(co-authored-by|signed-off-by)[ \t]*:[ \t]*(.*?)[ \t]*$", re.I | re.M)
IDENT = re.compile(r"^(.*?)\s*<([^<>]*)>")
US, RS = "\x1f", "\x1e"


def redact(value):
    return f"{value[:2]}..({len(value)})"


def git(repo, *args):
    # The checkout may belong to another uid (containers) and the HOME is
    # throwaway, so trust this one directory on the command line only.
    out = subprocess.run(["git", "-c", f"safe.directory={repo}", "-C", str(repo), *args],
                         capture_output=True, text=True, errors="replace")
    if out.returncode:
        raise RuntimeError(f"git {args[0]} failed: {out.stderr.strip()[:200]}")
    return out.stdout


def load_allowlist(path):
    pairs, emails = set(), set()
    for n, raw in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        m = IDENT.match(line)
        if not m or not m.group(2) or not line.endswith(">"):
            raise ValueError(f"{path}:{n}: expected 'Name <email>' or '<email>'")
        name, email = m.group(1).strip(), m.group(2).strip().lower()
        if name:
            pairs.add((name, email))
        else:
            emails.add(email)
    return pairs, emails


def load_patterns(env):
    """The author's private patterns: PRIME_AUTHOR_RE (CI) or the leaks in the
    private patterns file, exactly as tests/check-portable.sh uses them."""
    if env.get("PRIME_AUTHOR_RE"):
        return [re.compile(env["PRIME_AUTHOR_RE"], re.I)]
    path = env.get("PRIME_AUTHOR_PATTERNS") or os.path.join(env.get("HOME", ""), ".config/prime/author-patterns.json")
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    rows = data.get("leaks") if isinstance(data, dict) else None
    if not isinstance(rows, list) or not rows:
        return None
    return [re.compile(row[1]) for row in rows]


def read_baseline(path):
    for raw in Path(path).read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            commit, _, reason = line.partition(" ")
            if not re.fullmatch(r"[0-9a-f]{7,64}", commit) or not reason.strip():
                raise ValueError(f"{path}: expected '<commit hash> <reason>'")
            return commit, reason.strip()
    raise ValueError(f"{path}: no baseline line")


def records(repo, rng):
    """Yield (kind, object, field, name, email) for every identity in range."""
    commits = set(git(repo, "rev-list", *rng, "--").split())
    log = git(repo, "log", "--format=%H%x1f%an%x1f%ae%x1f%cn%x1f%ce%x1f%B%x1e", *rng, "--")
    for rec in log.split(RS):
        rec = rec.lstrip("\n")
        if not rec:
            continue
        h, an, ae, cn, ce, body = rec.split(US, 5)
        yield "commit", h, "author", an, ae
        yield "commit", h, "committer", cn, ce
        for field, value in trailers(body):
            yield ("commit", h, field) + value
    refs = git(repo, "for-each-ref", "refs/tags",
               "--format=%(objecttype)%1f%(objectname)%1f%(*objectname)%1f%(taggername)%1f%(taggeremail)%1f%(contents)%1e")
    for rec in refs.split(RS):
        rec = rec.lstrip("\n")
        if not rec:
            continue
        kind, obj, target, tn, te, body = rec.split(US, 5)
        if kind != "tag" or target not in commits:
            continue
        yield "tag", obj, "tagger", tn, te.strip().strip("<>")
        for field, value in trailers(body):
            yield ("tag", obj, field) + value


def trailers(body):
    for m in TRAILER.finditer(body):
        field = m.group(1).lower() + " trailer"
        ident = IDENT.match(m.group(2))
        yield field, ((ident.group(1).strip(), ident.group(2).strip()) if ident else (m.group(2), ""))


def problems(repo, rng, allow, patterns):
    """Return a list of (kind, object, field, reason, redacted identity)."""
    pairs, emails = allow
    found = []
    for kind, obj, field, name, email in records(repo, rng):
        approved = (name, email.lower()) in pairs or email.lower() in emails
        shown = f"{redact(name)} <{redact(email)}>"
        if not approved:
            found.append((kind, obj, field, "not on the approved list", shown))
        # Names are always checked. An approved identity's email was approved
        # whole (the project's GitHub no-reply address carries the account
        # name), so only emails outside the list are matched.
        checked = [name] if approved else [name, email]
        if patterns and any(p.search(v) for p in patterns for v in checked if v):
            found.append((kind, obj, field, "matches the author's private patterns", shown))
    return found


def show(found, limit=40):
    for kind, obj, field, reason, shown in found[:limit]:
        print(f"          {kind} {obj[:12]} {field}: {reason}: {shown}")
    if len(found) > limit:
        print(f"          ... and {len(found) - limit} more")


# ---------------------------------------------------------------- self-tests

class Sandbox:
    """A throwaway repo under $HOME with no user or system git config."""

    def __init__(self):
        self.dir = Path(tempfile.mkdtemp(prefix="identity-selftest.", dir=os.environ.get("HOME") or None))
        self.env = {"PATH": "/usr/bin:/bin", "HOME": str(self.dir), "GIT_CONFIG_NOSYSTEM": "1",
                    "GIT_CONFIG_GLOBAL": "/dev/null", "LANG": "C.UTF-8"}
        self.run("init", "-q", "-b", "main")
        self.n = 0

    def run(self, *args, **who):
        env = dict(self.env)
        for role in ("author", "committer"):
            name, email = who.get(role, ("Prime Linux", "250739078+Sean-Morrissey@users.noreply.github.com"))
            env[f"GIT_{role.upper()}_NAME"], env[f"GIT_{role.upper()}_EMAIL"] = name, email
        out = subprocess.run(["git", "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false",
                              "-C", str(self.dir), *args], env=env, capture_output=True, text=True)
        if out.returncode:
            raise RuntimeError(out.stderr)
        return out.stdout.strip()

    def commit(self, message="change", **who):
        self.n += 1
        self.run("commit", "-q", "--allow-empty", "-m", f"{self.n} {message}", **who)
        return self.run("rev-parse", "HEAD")

    def tag(self, name, message="release", tagger=None):
        who = {"committer": tagger} if tagger else {}
        self.run("tag", "-a", name, "-m", message, **who)

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)


def self_tests(allow):
    fail = 0
    secret = ("Zorvath Quillmere", "zorvath.quillmere@mail.invalid")   # stands in for a personal identity
    fake_patterns = [re.compile(r"(?i)quillmere")]

    def check(label, cond, detail=None):
        nonlocal fail
        if cond:
            print(f"  PASS  self-test: {label}")
        else:
            print(f"  FAIL  self-test: {label}")
            if detail:
                show(detail)
            fail += 1

    def fields(found):
        return sorted({f for _, _, f, _, _ in found})

    box = Sandbox()
    try:
        base = box.commit()
        co = "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
        box.commit(f"work\n\n{co}")                      # the project identity
        box.commit("web merge", committer=("GitHub", "noreply@github.com"))
        box.tag("v1", f"release\n\n{co}")
        found = problems(box.dir, [f"{base}..HEAD"], allow, fake_patterns)
        check("approved authors, committers, tagger and trailers pass", not found, found)

        # the suites' throwaway identities are not approved (one leaked into
        # published tags once: backlog D65)
        start = box.run("rev-parse", "HEAD")
        h = box.commit(author=("Alex Example", "alex@example.com"))
        box.tag("v1-qa", tagger=("Prime Local QA", "local@prime.invalid"))
        found = problems(box.dir, [f"{start}..HEAD"], allow, None)
        check("the test suites' identities (author, tagger) are not approved",
              fields(found) == ["author", "tagger"] and any(o == h for _, o, _, _, _ in found), found)

        cases = {
            "author": dict(author=secret),
            "committer": dict(committer=secret),
            "co-authored-by trailer": dict(message=f"x\n\nCo-Authored-By: {secret[0]} <{secret[1]}>"),
            "signed-off-by trailer": dict(message=f"x\n\nSigned-off-by: {secret[0]} <{secret[1]}>"),
        }
        for field, kw in cases.items():
            start = box.run("rev-parse", "HEAD")
            h = box.commit(**kw)
            found = problems(box.dir, [f"{start}..HEAD"], allow, None)
            check(f"an unapproved {field} fails, with hash and field",
                  fields(found) == [field] and all(o == h for _, o, _, _, _ in found), found)

        start = box.run("rev-parse", "HEAD")
        box.commit()
        box.tag("v2", tagger=secret)
        found = problems(box.dir, [f"{start}..HEAD"], allow, None)
        check("an unapproved tagger fails", fields(found) == ["tagger"], found)
        start = box.run("rev-parse", "HEAD")
        box.commit()
        box.tag("v3", f"notes\n\nSigned-off-by: {secret[0]} <{secret[1]}>")
        found = problems(box.dir, [f"{start}..HEAD"], allow, None)
        check("an unapproved trailer in a tag message fails", fields(found) == ["signed-off-by trailer"], found)

        start = box.run("rev-parse", "HEAD")
        box.commit(f"x\n\nCo-Authored-By: Claude Quillmere <noreply@anthropic.com>")
        found = problems(box.dir, [f"{start}..HEAD"], allow, fake_patterns)
        check("a name matching the private patterns fails even with an approved email",
              [r for _, _, _, r, _ in found] == ["matches the author's private patterns"], found)
        found = problems(box.dir, [f"{start}..HEAD"], allow, None)
        check("...and without the patterns the email-only entry lets it through", not found, found)

        start = box.run("rev-parse", "HEAD")
        box.commit(author=secret)
        found = problems(box.dir, [f"{start}..HEAD"], allow, None)
        import contextlib
        import io
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            show(found)
        out = buf.getvalue()
        check("redaction: the log shows the first 2 characters and the length only",
              secret[0] not in out and secret[1] not in out and "Quill" not in out and "quill" not in out
              and f"{secret[0][:2]}..({len(secret[0])})" in out and f"{secret[1][:2]}..({len(secret[1])})" in out)

        # baseline: an unapproved commit and tag at or before it are not checked
        box2 = Sandbox()
        try:
            box2.commit(author=secret)
            box2.tag("old", tagger=secret)
            marker = box2.commit(committer=secret)
            (box2.dir / "baseline.txt").write_text(f"# comment\n{marker} known limitation\n")
            commit, reason = read_baseline(box2.dir / "baseline.txt")
            box2.commit()
            box2.tag("new")
            found = problems(box2.dir, [f"{commit}..HEAD"], allow, None)
            check("baseline: history up to the baseline is not checked", not found and reason == "known limitation", found)
            box2.commit(author=secret)
            found = problems(box2.dir, [f"{commit}..HEAD"], allow, None)
            check("baseline: a commit after the baseline is checked", fields(found) == ["author"], found)
            all_found = problems(box2.dir, ["HEAD"], allow, None)
            check("full history sees the pre-baseline commit and tag",
                  Counter(f for _, _, f, _, _ in all_found) == Counter(author=2, committer=1, tagger=1), all_found)
            try:
                problems(box2.dir, ["0" * 40 + "..HEAD"], allow, None)
                check("an unknown baseline commit is an error, not a pass", False)
            except RuntimeError:
                check("an unknown baseline commit is an error, not a pass", True)
        finally:
            box2.close()

        # the gate convention: no patterns means a SKIP author line, never silence
        env = {"PATH": "/usr/bin:/bin", "HOME": str(box.dir), "PRIME_AUTHOR_PATTERNS": str(box.dir / "absent.json"),
               "PRIME_IDENTITY_RANGE": f"{base}..{base}", "PRIME_IDENTITY_REPO": str(box.dir), "LANG": "C.UTF-8"}
        run = subprocess.run([sys.executable, __file__, "--scan-only"], env=env, capture_output=True, text=True)
        check("without the private patterns the scan prints a SKIP author line",
              "\n  SKIP  author" in "\n" + run.stdout, None)
        pat = box.dir / "p.json"
        pat.write_text(json.dumps({"leaks": [["surname", "(?i)quillmere"]]}))
        env["PRIME_AUTHOR_PATTERNS"] = str(pat)
        run = subprocess.run([sys.executable, __file__, "--scan-only"], env=env, capture_output=True, text=True)
        check("with the patterns file it does not skip", run.returncode == 0 and "SKIP" not in run.stdout, None)
        env["PRIME_IDENTITY_RANGE"] = "HEAD"
        run = subprocess.run([sys.executable, __file__, "--all"], env=env, capture_output=True, text=True)
        check("--all reports unapproved identities, redacted, without failing",
              run.returncode == 0 and "not approved" in run.stdout and "Quill" not in run.stdout
              and "quill" not in run.stdout, None)
    finally:
        box.close()
    return fail


# ---------------------------------------------------------------- main

def main(argv):
    mode = argv[1] if len(argv) > 1 else ""
    if mode not in ("", "--all", "--self-test", "--scan-only"):
        print(__doc__)
        return 2
    allow = load_allowlist(ALLOWLIST)
    fail = 0
    if mode in ("", "--self-test"):
        fail += self_tests(allow)
        if mode == "--self-test":
            print()
            print("ALL PASSED" if not fail else f"{fail} FAILED")
            return 1 if fail else 0

    repo = Path(os.environ.get("PRIME_IDENTITY_REPO") or ROOT)
    patterns = load_patterns(os.environ)

    if mode == "--all":
        rng = (os.environ.get("PRIME_IDENTITY_RANGE") or "HEAD").split()
        try:
            found = problems(repo, rng, allow, patterns)
        except RuntimeError as e:
            print(f"  FAIL  could not read history: {e}")
            return 1
        print(f"  ..  report over {' '.join(rng)} (does not fail)")
        if patterns is None:
            print("  ..  private patterns not available: only the approved list was checked")
        objects = Counter()
        for kind, obj, field, reason, shown in found:
            objects[(kind, field, reason, shown)] += 1
        for (kind, field, reason, shown), n in sorted(objects.items()):
            short = "not approved" if reason.startswith("not") else "private pattern"
            print(f"  ..  {n:5d} {kind} {field}: {short}: {shown}")
        commits = {o for k, o, *_ in found if k == "commit"}
        tags = {o for k, o, *_ in found if k == "tag"}
        print(f"  ..  {len(found)} findings in {len(commits)} commits and {len(tags)} tags")
        return 0

    override = os.environ.get("PRIME_IDENTITY_RANGE")
    if override:
        rng, why = override.split(), "PRIME_IDENTITY_RANGE"
    else:
        try:
            commit, reason = read_baseline(BASELINE)
        except (OSError, ValueError) as e:
            print(f"  FAIL  baseline: {e}")
            return 1
        rng, why = [f"{commit}..HEAD"], f"baseline: {reason}"
    print(f"  ..  checking {' '.join(rng)} ({why})")
    try:
        found = problems(repo, rng, allow, patterns)
        count = len(git(repo, "rev-list", *rng, "--").split())
    except RuntimeError as e:
        print(f"  FAIL  could not read history: {e}")
        return fail + 1
    unapproved = [f for f in found if f[3].startswith("not")]
    private = [f for f in found if not f[3].startswith("not")]
    if unapproved:
        objs = {(k, o) for k, o, *_ in unapproved}
        print(f"  FAIL  {len(unapproved)} unapproved identities in {len(objs)} commits/tags of {count}:")
        show(unapproved)
        fail += 1
    else:
        print(f"  PASS  every identity in {count} commits and their tags is approved")
    if patterns is None:
        print("  SKIP  author patterns (set PRIME_AUTHOR_RE or PRIME_AUTHOR_PATTERNS)")
    elif private:
        print(f"  FAIL  {len(private)} identities match the author's private patterns:")
        show(private)
        fail += 1
    else:
        print("  PASS  no identity matches the author's private patterns")
    print()
    print("ALL PASSED" if not fail else f"{fail} FAILED")
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

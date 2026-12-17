#!/usr/bin/env python3
"""Queue desktop changes locally. Publish one exact approved review branch only."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REMOTE = "https://github.com/Sean-Morrissey/prime-linux.git"
sync = runpy.run_path(str(ROOT / "tools/sync-desktop.py"))
audit = runpy.run_path(str(ROOT / "tools/check-distribution.py"))["audit"]
Blocked = sync["Blocked"]


def git(*args, data=None, extra=None):
    env = dict(os.environ, GIT_NO_REPLACE_OBJECTS="1", GIT_TERMINAL_PROMPT="0")
    env.update(extra or {})
    return subprocess.check_output(["git", "-C", ROOT, *args],
                                   input=data, stderr=subprocess.DEVNULL, env=env).decode().strip()


def paths():
    return sorted(p for p in git("ls-files", "-z").split("\0")
                  if sync["ALLOWED"].fullmatch(p) and not sync["PRIVATE"].search(p))


def queue():
    folder = Path.home() / ".local/state/prime/desktop-review"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    if folder.resolve() != folder or folder.stat().st_uid != os.getuid() or folder.stat().st_mode & 0o077:
        raise Blocked("unsafe state directory")
    target = folder / "queue.json"
    if target.is_symlink():
        raise Blocked("unsafe state file")
    previous = json.loads(target.read_text()) if target.exists() else {}
    pending = {}
    patterns = sync["rules"]()
    for name in paths():
        try:
            item = sync["proposal"](name, patterns)
        except (OSError, Blocked):
            continue
        if item:
            pending[name] = item[0]
    if previous != pending:
        with tempfile.NamedTemporaryFile(dir=folder, mode="w", delete=False) as out:
            json.dump(pending, out, sort_keys=True)
        os.replace(out.name, target)
        if pending:
            try:
                subprocess.run(["notify-send", "Prime desktop changes",
                    f"{len(pending)} eligible files. Review with tools/desktop-review.py --list."],
                    timeout=5, check=False)
            except (OSError, subprocess.TimeoutExpired):
                pass
    print(f"{len(pending)} eligible differences. No upload.")


def review(name, approval):
    if name not in paths():
        raise Blocked("unmapped or private")
    item = sync["proposal"](name, sync["rules"]())
    if not item:
        raise Blocked("no pending change")
    base = git("rev-parse", "--verify", "HEAD")
    digest, _, before, after, mode = item
    if git("rev-parse", base+":"+name) != git("hash-object", "--stdin", data=before.encode()):
        raise Blocked("baseline changed")
    ticket = hashlib.sha256((REMOTE + "\0" + base + "\0" + digest).encode()).hexdigest()
    branch = "review/desktop-" + ticket[:20]
    if not approval:
        sync["show"](name, item, False)
        print(f"Proposed GitHub branch {branch} from {base}\nPublication ID  {ticket}")
        return
    if approval != ticket:
        raise Blocked("changed approval")
    if git("ls-remote", "--get-url", REMOTE) != REMOTE:
        raise Blocked("unexpected remote rewrite")
    expected = base + "\trefs/heads/main"
    if git("ls-remote", "--exit-code", REMOTE, "refs/heads/main") != expected:
        raise Blocked("review from the current GitHub main first")
    if audit(ROOT, base):
        raise Blocked("current main fails distribution checks")
    with tempfile.TemporaryDirectory() as tmp:
        env = {"GIT_INDEX_FILE": str(Path(tmp) / "index")}
        git("read-tree", base, extra=env)
        blob = git("hash-object", "-w", "--stdin", data=after.encode())
        git("update-index", "--add", "--cacheinfo", f"100{mode:o},{blob},{name}", extra=env)
        tree = git("write-tree", extra=env)
        if audit(ROOT, tree) or git("diff", "--name-only", base, tree) != name:
            raise Blocked("tree rejected")
        if sync["proposal"](name, sync["rules"]()) != item or git("rev-parse", "HEAD") != base:
            raise Blocked("changed after review")
        author = {"GIT_"+role+"_"+k:v for role in ("AUTHOR","COMMITTER")
                  for k,v in (("NAME","Prime desktop review"),("EMAIL","desktop@prime.invalid"))}
        commit = git("commit-tree", tree, "-p", base, "-m", "Review desktop change in "+name, extra=author)
        ref = "refs/heads/"+branch
        git("-c", "push.followTags=false", "push", "--force-with-lease="+ref+":",
            REMOTE, commit+":"+ref)
        print(f"Created {branch}. Main and release channels unchanged.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    group = p.add_mutually_exclusive_group()
    group.add_argument("--queue", action="store_true")
    group.add_argument("--list", action="store_true")
    group.add_argument("--only")
    p.add_argument("--approve-publication")
    args = p.parse_args()
    if args.approve_publication is not None and not args.only:
        p.error("publication requires --only and the exact Publication ID")
    try:
        if args.queue:
            queue()
        elif args.only:
            review(args.only, args.approve_publication)
        else:
            subprocess.run([sys.executable, ROOT / "tools/sync-desktop.py", "--list"], check=True)
    except (OSError, ValueError, TypeError, KeyError, Blocked, subprocess.CalledProcessError):
        sys.exit("Stopped. Recheck privacy rules, clean base, GitHub main and the exact approval.")

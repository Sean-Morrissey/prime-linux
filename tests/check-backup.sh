#!/usr/bin/env bash
# prime-backup on real filesystems: small tmpfs and bind-mounted "drives" inside an
# unprivileged user + mount namespace, so "No space left on device" and an unplugged
# drive are real, and nothing on this machine is mounted or touched. Real FAT/exFAT
# USB drives, udisks2 and hot-unplug are proven in tests/vm/backup/.
#   bash tests/check-backup.sh
set -euo pipefail
cd "$(dirname "$0")/.."
command -v rsync >/dev/null || { echo "SKIP: rsync isn't installed"; exit 0; }
unshare -rm true 2>/dev/null || { echo "SKIP: user namespaces aren't available"; exit 0; }
exec unshare -rm env -i PATH=/usr/bin:/bin LANG=C.UTF-8 python3 -B - "$PWD" <<'PY'
import json, os, subprocess, sys, tempfile, time, datetime as dt, runpy
from pathlib import Path

repo = Path(sys.argv[1])
tool = str(repo / "layer/bin/prime-backup")
root = Path(tempfile.mkdtemp())
home, media, disk2 = root / "home", root / "media", root / "disk2"
for p in (home, media / "USB", media / "Disk2", disk2):
    p.mkdir(parents=True)
# rsync at a steady 3 MB/s, so Stop and unplugging always land while a backup is still copying
slow = root / "bin"
slow.mkdir()
(slow / "rsync").write_text('#!/bin/sh\nexec /usr/bin/rsync --bwlimit=3000 "$@"\n')
(slow / "rsync").chmod(0o755)
(slow / "findmnt").write_text('#!/bin/sh\nfor a; do last="$a"; done\n'
                              'case "$last" in *"/Stick"*) echo exfat ;; *) exec /usr/bin/findmnt "$@" ;; esac\n')
# sync fails always (sync-fails), only on its Nth call from now (sync-fail-at holds N), or is slow (sync-slow)
(slow / "sync").write_text('#!/bin/sh\nr="$HOME/.."\n'
                           '[ -e "$r/sync-fails" ] && { echo "sync: I/O error" >&2; exit 1; }\n'
                           'if [ -e "$r/sync-fail-at" ]; then n=$(( $(cat "$r/sync-count" 2>/dev/null || echo 0) + 1 )); '
                           'echo $n > "$r/sync-count"; [ "$n" = "$(cat "$r/sync-fail-at")" ] && { echo "sync: I/O error" >&2; exit 1; }; fi\n'
                           '[ -e "$r/sync-slow" ] && sleep 3\n'
                           'exec /usr/bin/sync "$@"\n')
for t in ("findmnt", "sync"):
    (slow / t).chmod(0o755)
# rsync also renames a file just after staging when $root/rename-after-stage holds "old\tnew"
(slow / "rsync").write_text('#!/bin/sh\n/usr/bin/rsync --bwlimit=3000 "$@"; rc=$?\n'
                            'r="$HOME/.."\n'
                            'case " $* " in *" --compare-dest "*) if [ -e "$r/rename-after-stage" ]; then '
                            'IFS="$(printf \'\\t\')" read -r a b < "$r/rename-after-stage"; mv "$HOME/$a" "$HOME/$b"; '
                            'rm "$r/rename-after-stage"; fi ;; esac\nexit $rc\n')
# Faults inside prime-backup itself, each once, armed by a file in $root:
#   fail-listdir   (an absolute path)  os.listdir of it fails
#   fail-scandir   (a path suffix)     reading that staged folder fails
#   fail-replace   (N)                 the Nth file moved into Latest fails
#   fail-unlink    (a file name)       deleting that file from Latest fails
#   fail-readid    (anything)          the drive's id, read back after writing it, is something else
faults = root / "faults"
faults.mkdir()
(faults / "sitecustomize.py").write_text(r'''
import errno, os
_r = os.path.join(os.environ.get("HOME", "/"), "..")
def _armed(name):
    p = os.path.join(_r, name)
    try:
        with open(p) as f:
            return p, f.read().strip()
    except OSError:
        return None, None
def _fire(p):
    os.unlink(p)
    raise OSError(errno.EIO, "Input/output error (injected)")
_listdir, _scandir, _replace, _unlink = os.listdir, os.scandir, os.replace, os.unlink
def listdir(path="."):
    p, v = _armed("fail-listdir")
    if p and os.fspath(path) == v:
        _fire(p)
    return _listdir(path)
def scandir(path="."):
    p, v = _armed("fail-scandir")
    if p and isinstance(path, (str, bytes)) and "/.in-progress/" in os.fsdecode(path) + "/" and os.fsdecode(path).endswith(v):
        _fire(p)
    return _scandir(path)
_moves = [0]
def replace(src, dst, *a, **k):
    p, v = _armed("fail-replace")
    if p and "/Latest/" in os.fsdecode(dst):
        _moves[0] += 1
        if _moves[0] == int(v):
            _fire(p)
    return _replace(src, dst, *a, **k)
def unlink(path, *a, **k):
    p, v = _armed("fail-unlink")
    if p and not k.get("dir_fd") and "/Latest/" in os.fsdecode(path) and os.fsdecode(path).endswith("/" + v):
        _fire(p)
    return _unlink(path, *a, **k)
os.listdir, os.scandir, os.replace, os.unlink = listdir, scandir, replace, unlink
import builtins, io
_open = builtins.open
_written = []
def open_(file, mode="r", *a, **k):
    p = None
    if str(file).endswith(".prime-backup-id"):
        if "w" in mode:
            _written.append(file)
        elif _written:                        # reading back what was just written gives something else
            p, v = _armed("fail-readid")
    if p:
        os.unlink(p)
        return io.StringIO("not-what-was-written\n")
    return _open(file, mode, *a, **k)
builtins.open = open_
''')
env = dict(os.environ, HOME=str(home), USER="tester", PRIME_BACKUP_MEDIA=str(media),
           PATH=f"{slow}:{os.environ['PATH']}", PYTHONPATH=str(faults))
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def pb(*args, check_rc=None):
    r = subprocess.run([tool, *args], env=env, capture_output=True, text=True, timeout=120)
    out = json.loads(r.stdout) if r.stdout.strip().startswith(("{", "[")) else r.stdout
    if check_rc is not None:
        assert r.returncode == check_rc, (args, r.returncode, r.stdout, r.stderr)
    return r.returncode, out

def mount(*a):
    subprocess.run(["mount", *a], check=True)

def backups_dir(drive):
    return media / drive / "Prime Backups" / f"tester@{os.uname().nodename}"

def complete(drive):
    d = backups_dir(drive)
    return sorted(p for p in d.iterdir() if p.name[:2] == "20") if d.exists() else []

# a home folder with the usual mix
(home / "Documents").mkdir()
(home / "Documents/letter.txt").write_text("Dear Sam,\nversion one\n")
(home / "Pictures").mkdir()
(home / "Pictures/photo.raw").write_bytes(os.urandom(300_000))
(home / ".cache").mkdir()
(home / ".cache/huge.bin").write_bytes(b"x" * 100_000)
(home / "link-to-letter").symlink_to("Documents/letter.txt")
(home / "Locked").mkdir()
(home / "Locked/inside.txt").write_text("kept")
os.chmod(home / "Locked", 0o555)
mount("-t", "tmpfs", "-o", "size=12m", "tmpfs", str(media / "USB"))
mount("-t", "tmpfs", "-o", "size=40m", "tmpfs", str(disk2))    # a second drive, plugged in later

# ── choosing a drive ──────────────────────────────────────────────────────
rc, ds = pb("drives", check_rc=0)
assert [d["label"] for d in ds] == ["USB"], ds     # Disk2 is an empty folder on the home disk until plugged in
usb = next(d for d in ds if d["label"] == "USB")
assert usb["versions"] and usb["writable"] and usb["fstype"] == "tmpfs" and usb["total"] >= 12 * 1024 * 1024 - 4096
passed("the plugged-in drive is offered, with its size, and it can keep versions; a folder on the home disk isn't")
rc, out = pb("now")
assert rc == 2 and out["result"] == "none", out
passed("Back up now before choosing a drive says to choose one, and does nothing")
rc, out = pb("choose", str(media / "USB"), check_rc=0)
assert (media / "USB/Prime Backups/.prime-backup-id").exists() and out["versions"]
rc, st = pb("status", check_rc=0)
assert st["chosen"] and st["connected"] and st["label"] == "USB" and st["count"] == 0
passed("choosing it marks the drive, and status says it's connected with no backups yet")

# ── a first and a second backup ───────────────────────────────────────────
rc, out = pb("now", check_rc=0)
first = complete("USB")
assert len(first) == 1 and out["result"] == "ok", (first, out)
b1 = first[0]
assert (b1 / "Documents/letter.txt").read_text() == "Dear Sam,\nversion one\n"
assert (b1 / "Pictures/photo.raw").read_bytes() == (home / "Pictures/photo.raw").read_bytes()
assert (b1 / "link-to-letter").is_symlink() and (b1 / "Locked/inside.txt").read_text() == "kept"
assert not (b1 / ".cache/huge.bin").exists()
assert not (backups_dir("USB") / ".in-progress").exists()
passed("the first backup is a complete ordinary folder: files, a symlink, a locked folder; caches left out")
time.sleep(1.1)                                     # backup names are per second
(home / "Documents/letter.txt").write_text("Dear Sam,\nversion two\n")
(home / "Pictures/photo.raw").unlink()
rc, out = pb("now", check_rc=0)
b1, b2 = complete("USB")
assert (b2 / "Documents/letter.txt").read_text().endswith("version two\n") and not (b2 / "Pictures/photo.raw").exists()
assert (b1 / "Documents/letter.txt").read_text().endswith("version one\n") and (b1 / "Pictures/photo.raw").exists()
passed("the second backup has today's files; the first still has yesterday's, deleted photo included")
assert (b1 / "Locked/inside.txt").stat().st_ino == (b2 / "Locked/inside.txt").stat().st_ino
passed("an unchanged file is shared between backups (hard link), so each costs only what changed")
rc, items = pb("list", check_rc=0)
assert [i["name"] for i in items] == [b2.name, b1.name]
passed("list gives the backups newest first")

# ── getting a file back ───────────────────────────────────────────────────
import shutil
shutil.copy2(b1 / "Pictures/photo.raw", home / "Pictures/photo.raw")
shutil.copy2(b1 / "Documents/letter.txt", home / "Documents/letter (restored).txt")
assert (home / "Documents/letter (restored).txt").read_text().endswith("version one\n")
assert (home / "Pictures/photo.raw").read_bytes() == (b1 / "Pictures/photo.raw").read_bytes()
passed("a deleted photo and an old version of a letter come back, byte for byte, from the first backup")

# ── stopping a backup ─────────────────────────────────────────────────────
bulk = home / "Bulk"
bulk.mkdir()
for i in range(3000):
    (bulk / f"f{i:05}.txt").write_text("x" * 2000)
before = complete("USB")
p = subprocess.Popen([tool, "now"], env=env, stdout=subprocess.PIPE, text=True)
for _ in range(200):
    if (backups_dir("USB") / ".in-progress").exists():
        break
    time.sleep(.01)
rc, out = pb("stop")
res = json.loads(p.communicate(timeout=60)[0])
assert res["result"] == "cancelled", res
assert complete("USB") == before and not (backups_dir("USB") / ".in-progress").exists()
assert (before[-1] / "Documents/letter.txt").read_text().endswith("version two\n")
passed("Stop mid-backup: it ends, the half-made backup is removed, earlier backups untouched")
rc, st = pb("status", check_rc=0)
assert not st["running"] and st["result"] == "cancelled"
shutil.rmtree(bulk)

# ── a full drive ──────────────────────────────────────────────────────────
time.sleep(1.1)
(home / "big.iso").write_bytes(os.urandom(13 * 1024 * 1024))
rc, out = pb("now")
assert rc == 1 and out["result"] == "full", out
left = complete("USB")
assert len(left) == 1 and left[0] == before[-1], (left, before)
assert (left[0] / "Documents/letter.txt").read_text().endswith("version two\n")
assert not (backups_dir("USB") / ".in-progress").exists()
passed("drive full: the oldest backup made way first; when even that wasn't enough, the newest is kept intact")
assert "full" in out["message"] and "untouched" in out["message"]
(home / "big.iso").unlink()

# ── an unplugged drive ────────────────────────────────────────────────────
mount("--bind", str(disk2), str(media / "Disk2"))
rc, st = pb("status", check_rc=0)
assert st["last"], st
pb("choose", str(media / "Disk2"), check_rc=0)
rc, st = pb("status", check_rc=0)
assert st["last"] is None and st["result"] == "" and st["count"] == 0, st
passed("choosing another drive: USB's last backup isn't shown as this one's, it has none yet")
pb("now", check_rc=0)
kept = complete("Disk2")
bulk.mkdir()
for i in range(3000):
    (bulk / f"f{i:05}.txt").write_text("y" * 2000)
time.sleep(1.1)
p = subprocess.Popen([tool, "now"], env=env, stdout=subprocess.PIPE, text=True)
for _ in range(200):
    if (backups_dir("Disk2") / ".in-progress").exists():
        break
    time.sleep(.01)
subprocess.run(["umount", "-l", str(media / "Disk2")], check=True)
res = json.loads(p.communicate(timeout=60)[0])
assert res["result"] == "unplugged", res
rc, st = pb("status", check_rc=0)
assert st["chosen"] and not st["connected"] and not st["running"]
rc, out = pb("now")
assert rc == 3 and out["message"] == "Disk2 isn't plugged in", out
passed("unplugged mid-backup: it says so; Back up now then says the drive isn't plugged in")
mount("--bind", str(disk2), str(media / "Disk2"))
assert complete("Disk2") == kept and (kept[0] / "Documents/letter.txt").exists()
time.sleep(1.1)
pb("now", check_rc=0)
assert len(complete("Disk2")) == 2 and not (backups_dir("Disk2") / ".in-progress").exists()
passed("plugged back in: the earlier backup is intact, the half-made one is cleared, and the next backup completes")

# ── automatic backups ─────────────────────────────────────────────────────
n = len(complete("Disk2"))
pb("auto", check_rc=0)
assert len(complete("Disk2")) == n
passed("the hourly timer does nothing when the last backup is less than an hour old")
state = home / ".local/state/prime/backup-state.json"
s = json.loads(state.read_text())
s["last"] = time.time() - 3700
state.write_text(json.dumps(s))
time.sleep(1.1)
pb("auto", check_rc=0)
assert len(complete("Disk2")) == n + 1
passed("after an hour, the timer backs up by itself")
pb("set-auto", "off", check_rc=0)
s = json.loads(state.read_text())
s["last"] = time.time() - 3700
state.write_text(json.dumps(s))
time.sleep(1.1)
pb("auto", check_rc=0)
assert len(complete("Disk2")) == n + 1
passed("with automatic backups off, the timer never backs up")

# ── which old backups are let go ──────────────────────────────────────────
g = runpy.run_path(tool, run_name="thin")
now = dt.datetime(2026, 12, 19, 12, 0)
items = [(f"{h}h", now - dt.timedelta(hours=h), "") for h in range(0, 24 * 60, 6)]
gone = {n for n, _w, _p in g["thin"](sorted(items, key=lambda i: i[1], reverse=True), now)}
kept_ = [i for i in items if i[0] not in gone]
assert all(i[0] not in gone for i in items if now - i[1] <= dt.timedelta(days=1))
days = [i[1].date() for i in kept_ if dt.timedelta(days=1) < now - i[1] <= dt.timedelta(days=31)]
assert len(days) == len(set(days))
weeks = [i[1].isocalendar()[:2] for i in kept_ if now - i[1] > dt.timedelta(days=31)]
assert len(weeks) == len(set(weeks)) and "0h" not in gone
passed("old backups thin out like a Mac's: all from the last day, one a day for a month, one a week after")

# ── the drive reports an error while saving ───────────────────────────────
n = len(complete("Disk2"))
last = json.loads(state.read_text()).get("last")
(root / "sync-fails").touch()
(home / "Documents/new.txt").write_text("new")
time.sleep(1.1)
rc, out = pb("now")
(root / "sync-fails").unlink()
assert rc == 1 and out["result"] == "failed" and "error while saving" in out["message"], out
assert len(complete("Disk2")) == n and not (backups_dir("Disk2") / ".in-progress").exists()
assert json.loads(state.read_text()).get("last") == last
passed("the drive reports an error while saving: not called backed up, no new backup counted, last time unchanged")

for at, when in ((2, "after it was renamed"), (3, "after it was written down as complete")):
    (root / "sync-count").write_text("0")
    (root / "sync-fail-at").write_text(str(at))
    time.sleep(1.1)
    rc, out = pb("now")
    (root / "sync-fail-at").unlink()
    assert rc == 1 and out["result"] == "failed" and "error while saving" in out["message"], (at, out)
    assert len(complete("Disk2")) == n and len(pb("list", check_rc=0)[1]) == n, at
    assert json.loads(state.read_text()).get("last") == last
    passed(f"an error while saving {when}: it doesn't appear as a backup, and older ones weren't let go")
bogus = backups_dir("Disk2") / "2026-01-01 000000"         # a folder whose saving failed, left by an older Prime
bogus.mkdir()
assert len(pb("list", check_rc=0)[1]) == n
time.sleep(1.1)
pb("now", check_rc=0)
assert not bogus.exists() and len(complete("Disk2")) == n + 1
passed("a backup folder that was never written down as complete isn't offered, and is cleared by the next backup")
(backups_dir("Disk2") / ".prime-complete").unlink()        # a drive from before the list
assert len(pb("list", check_rc=0)[1]) == n + 1
time.sleep(1.1)
pb("now", check_rc=0)
assert len(pb("list", check_rc=0)[1]) == n + 2 == len(complete("Disk2"))
passed("a drive from before the list: its backups all still count, and are kept")
n = len(complete("Disk2"))
(root / "sync-slow").touch()
(home / "Documents/another.txt").write_text("another")
time.sleep(1.1)
p = subprocess.Popen([tool, "now"], env=env, stdout=subprocess.PIPE, text=True)
for _ in range(1000):
    if json.loads(state.read_text() or "{}").get("finishing"):
        break
    time.sleep(.01)
else:
    raise AssertionError("never reached finishing")
rc, out = pb("stop")
res = json.loads(p.communicate(timeout=60)[0])
(root / "sync-slow").unlink()
assert res["result"] == "ok" and rc == 0 and out["ok"] and out["result"] == "ok" and "complete" in out["message"], (out, res)
assert len(complete("Disk2")) == n + 1
passed("Stop while it's saving the last of a backup: it finishes, and Stop says the backup is complete, not stopped")
s = json.loads(state.read_text())                          # history from before drives were told apart
s.pop("drive", None)
s["last"] = time.time()
state.write_text(json.dumps(s))
rc, st = pb("status", check_rc=0)
assert st["last"] != s["last"] and st["result"] == "", st      # the drive's own newest backup, not the old record
n = len(complete("Disk2"))
time.sleep(1.1)
pb("set-auto", "on", check_rc=0)
pb("auto", check_rc=0)
assert len(complete("Disk2")) == n + 1
passed("history from before drives were told apart isn't trusted: the timer backs up instead of waiting an hour")
(root / "sync-fails").touch()
rc, out = pb("choose", str(media / "USB"))
(root / "sync-fails").unlink()
assert rc == 1 and not out["ok"] and "error while saving" in out["message"], out
assert pb("status", check_rc=0)[1]["label"] == "Disk2"
passed("choosing a drive that reports an error while saving fails, and the drive in use stays chosen")
(root / "fail-readid").write_text("1")
rc, out = pb("choose", str(media / "USB"))
(root / "fail-readid").unlink(missing_ok=True)
assert rc == 1 and not out["ok"], out
assert pb("status", check_rc=0)[1]["label"] == "Disk2"
passed("choosing a drive whose id reads back different from what was written fails; the drive in use stays chosen")

# ── a FAT/exFAT stick keeps one copy; Stop leaves it exactly as it was ────
stick = media / "Stick"
stick.mkdir()
mount("-t", "tmpfs", "-o", "size=40m", "tmpfs", str(stick))
pb("set-auto", "on", check_rc=0)
pb("choose", str(stick), check_rc=0)
pb("now", check_rc=0)
latest = backups_dir("Stick") / "Latest"
assert (latest / "Documents/letter.txt").exists() and (latest / "Documents/new.txt").exists()
def tree(d):
    return {str(p.relative_to(d)): p.read_bytes() for p in d.rglob("*") if p.is_file()}
was = tree(latest)
(home / "Documents/new.txt").unlink()                      # deleted on the computer…
(home / "Documents/letter.txt").write_text("Dear Sam,\nversion three\n")   # …and changed
bulk.mkdir(exist_ok=True)
for i in range(3000):
    (bulk / f"g{i:05}.txt").write_text("z" * 2000)
time.sleep(1.1)
p = subprocess.Popen([tool, "now"], env=env, stdout=subprocess.PIPE, text=True)
for _ in range(400):
    if (backups_dir("Stick") / ".in-progress").exists():
        break
    time.sleep(.01)
rc, out = pb("stop")
res = json.loads(p.communicate(timeout=60)[0])
assert res["result"] == "cancelled" and "untouched" in res["message"], res
assert tree(latest) == was and not (backups_dir("Stick") / ".in-progress").exists()
assert [i["name"] for i in pb("list", check_rc=0)[1]] == ["Latest"]
passed("exFAT single copy: Stop mid-backup leaves it exactly as it was — the deleted file and the old letter still there")
# a full stick: the copy that's there stays exactly as it was too
(home / "big.iso").write_bytes(os.urandom(30 * 1024 * 1024))
rc, out = pb("now")
(home / "big.iso").unlink()
assert rc == 1 and out["result"] == "full" and "untouched" in out["message"], out
assert tree(latest) == was and not (backups_dir("Stick") / ".in-progress").exists()
passed("exFAT single copy: a full drive leaves it exactly as it was")
shutil.rmtree(bulk)
(home / "App/.~tmp~").mkdir(parents=True)                  # a folder some app made, with rsync's old name
(home / "App/.~tmp~/keep.txt").write_text("mine")
(home / "Documents/Became a folder").write_text("was a file")
pb("now", check_rc=0)
assert not (latest / "Documents/new.txt").exists() and "version three" in (latest / "Documents/letter.txt").read_text()
passed("exFAT single copy: a finished backup brings it up to date")
(home / "Documents/Became a folder").unlink()
(home / "Documents/Became a folder").mkdir()
(home / "Documents/Became a folder/inside.txt").write_text("now a folder")
p = subprocess.Popen([tool, "now"], env=env, stdout=subprocess.PIPE, text=True)
for _ in range(400):
    if (backups_dir("Stick") / ".in-progress").exists():
        break
    time.sleep(.01)
pb("stop")
p.communicate(timeout=60)
pb("now", check_rc=0)
assert (latest / "App/.~tmp~/keep.txt").read_text() == "mine"
assert (latest / "Documents/Became a folder/inside.txt").read_text() == "now a folder"
assert not (backups_dir("Stick") / ".in-progress").exists()
passed("exFAT single copy: a folder of yours named like rsync's hidden ones survives a Stop; a file that became a folder is copied")
(home / "Documents/letter.txt").write_text("Dear Sam,\nversion four\n")
time.sleep(1.1)
(root / "sync-count").write_text("0")
(root / "sync-fail-at").write_text("2")             # fine while marking it unfinished, fails once it's moved into place
rc, out = pb("now")
(root / "sync-fail-at").unlink()
assert rc == 1 and out["result"] == "failed" and "can't be trusted" in out["message"], out
rc, st = pb("status", check_rc=0)
assert st["count"] == 0 and pb("list", check_rc=0)[1] == [], st
passed("exFAT single copy: an error while saving the moved copy means it isn't offered as a backup")
pb("now", check_rc=0)
assert [i["name"] for i in pb("list", check_rc=0)[1]] == ["Latest"] and "version four" in (latest / "Documents/letter.txt").read_text()
passed("exFAT single copy: the next backup completes it and it counts again")
def offered():
    return [i["name"] for i in pb("list", check_rc=0)[1]]
def arm(name, value):
    (root / name).write_text(value)
def disarm():
    for n in ("fail-listdir", "fail-scandir", "fail-replace", "fail-unlink", "sync-fail-at", "rename-after-stage"):
        (root / n).unlink(missing_ok=True)

# C1: a file renamed while the backup runs, after its folder was staged: the old or new name survives
(home / "Docs2").mkdir()
(home / "Docs2/only-copy.txt").write_text("precious")
pb("now", check_rc=0)
for i in range(40):
    (home / f"Docs2/fresh{i}.txt").write_text(f"fresh {i}")
arm("rename-after-stage", "Docs2/only-copy.txt\tDocs2/renamed.txt")
rc, out = pb("now")
disarm()
assert not (root / "rename-after-stage").exists(), "the rename never happened"
survived = [n for n in ("only-copy.txt", "renamed.txt") if (latest / "Docs2" / n).exists()]
assert survived or "Latest" not in offered(), (rc, out, offered())
assert all((latest / "Docs2" / n).read_text() == "precious" for n in survived)
passed("exFAT single copy: a file renamed mid-backup keeps a saved version under its old or new name")
pb("now", check_rc=0)
assert (latest / "Docs2/renamed.txt").read_text() == "precious"

# C2: a staged folder that can't be read: the backup isn't offered, and the next one completes it
(home / "Docs3/deep").mkdir(parents=True)
(home / "Docs3/deep/new-thing.txt").write_text("must be saved")
arm("fail-scandir", "/Docs3/deep")
rc, out = pb("now")
disarm()
assert rc == 1 and out["result"] != "ok" and "Latest" not in offered(), (rc, out, offered())
passed("exFAT single copy: a folder that can't be read while saving means the backup isn't offered")
pb("now", check_rc=0)
assert offered() == ["Latest"] and (latest / "Docs3/deep/new-thing.txt").read_text() == "must be saved"
passed("exFAT single copy: the next backup completes it and it counts again")

# C3: a move fails halfway, then the next run's first save fails: still not offered
for i in range(6):
    (home / f"Docs3/m{i}.txt").write_text(f"move {i}")
arm("fail-replace", "3")
rc, out = pb("now")
disarm()
assert rc == 1 and "Latest" not in offered(), (rc, out, offered())
(root / "sync-count").write_text("0")
arm("sync-fail-at", "1")
(home / "Docs3/m0.txt").write_text("changed again")
rc, out = pb("now")
disarm()
assert rc == 1 and "Latest" not in offered(), (rc, out, offered())
rc, st = pb("status", check_rc=0)
assert st["count"] == 0, st
passed("exFAT single copy: a half-moved copy stays unoffered when the next attempt fails before moving anything")
pb("now", check_rc=0)
assert offered() == ["Latest"] and (latest / "Docs3/m0.txt").read_text() == "changed again"
# the save after it's written down as complete fails: not offered
(home / "Docs3/m1.txt").write_text("changed too")
(root / "sync-count").write_text("0")
arm("sync-fail-at", "3")
rc, out = pb("now")
disarm()
assert rc == 1 and out["result"] == "failed" and "Latest" not in offered(), (rc, out, offered())
passed("exFAT single copy: an error saving the list that makes it count leaves it unoffered")
pb("now", check_rc=0)
# clearing a file you deleted fails: not offered
(home / "Docs3/m2.txt").unlink()
arm("fail-unlink", "m2.txt")
rc, out = pb("now")
disarm()
assert rc == 1 and out["result"] == "failed" and "Latest" not in offered(), (rc, out, offered())
passed("exFAT single copy: when a deleted file can't be cleared from the copy, it isn't offered")
pb("now", check_rc=0)
assert offered() == ["Latest"] and not (latest / "Docs3/m2.txt").exists()
subprocess.run(["umount", str(stick)], check=True)
pb("choose", str(media / "Disk2"), check_rc=0)

# C4: a drive from before the list whose folder can't be read once: no history is lost
dated = complete("Disk2")
assert len(dated) >= 2, dated
(backups_dir("Disk2") / ".prime-complete").unlink()
arm("fail-listdir", str(backups_dir("Disk2")))
time.sleep(1.1)
rc, out = pb("now")
disarm()
assert all(d.exists() for d in dated), (rc, out)
time.sleep(1.1)
pb("now", check_rc=0)
assert all(d.exists() for d in dated), [d for d in dated if not d.exists()]
passed("a read error while reading an older drive's backups keeps every dated backup")
# a damaged list: nothing unfinished is offered, and nothing is cleared
unfinished = backups_dir("Disk2") / "2026-01-02 000000"
unfinished.mkdir()
(backups_dir("Disk2") / ".prime-complete").write_text("{not json")
assert unfinished.name not in offered()
time.sleep(1.1)
rc, out = pb("now")
assert rc == 1 and out["result"] == "failed" and all(d.exists() for d in dated), (rc, out)
assert unfinished.name not in offered()
passed("a damaged list of finished backups: nothing unfinished is offered and nothing is let go")
unfinished.rmdir()
(backups_dir("Disk2") / ".prime-complete").write_text(json.dumps(sorted(d.name for d in complete("Disk2"))))

# FAT and exFAT store some names differently from how HOME has them: no case (Docs = docs) and
# no trailing dot ("draft." is saved as "draft"). The single copy must not be cleared of them,
# nor called incomplete because of them. And a listing line Prime can't read stops the run.
import importlib.machinery, importlib.util, types
spec = importlib.util.spec_from_loader("pbmod", importlib.machinery.SourceFileLoader("pbmod", tool))
pbm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pbm)
fh, fl = root / "fat-home", root / "fat-latest"
for d in (fh / "Docs", fl / "docs"):
    d.mkdir(parents=True)
(fh / "Docs/plan.txt").write_text("p"); (fl / "docs/plan.txt").write_text("p")
(fh / "draft.").write_text("d"); (fl / "draft").write_text("d")
(fl / "gone.txt").write_text("deleted at home")
pbm.HOME = str(fh)
pbm.prune(str(fl), {"Docs/plan.txt", "draft."}, {"Docs"})
assert (fl / "docs/plan.txt").exists() and (fl / "draft").exists() and not (fl / "gone.txt").exists(), \
    sorted(str(x.relative_to(fl)) for x in fl.rglob("*"))
assert pbm.missing(str(fl), {"Docs/plan.txt", "draft."}) == []
(fh / "Docs/new.txt").write_text("n")
assert pbm.missing(str(fl), {"Docs/plan.txt", "draft.", "Docs/new.txt"}) == ["Docs/new.txt"]
# …and no more than the drive does: these are different names on FAT and exFAT too
assert pbm.fat_name("Straße") != pbm.fat_name("Strasse") and pbm.fat_name("notes ") != pbm.fat_name("notes")
passed("FAT/exFAT single copy: a folder renamed only in case, or a name ending in a dot, isn't cleared or called missing")
real_run = pbm.subprocess.run
pbm.subprocess.run = lambda *a, **k: types.SimpleNamespace(
    returncode=0, stderr=b"", stdout=b"drwxr-xr-x  0 2026/12/20 10:00:00 .\n-rw-r--r--  5 10000/01/01 00:00:00 far-future.txt\n")
try:
    pbm.inventory([])
    raised = False
except OSError:
    raised = True
pbm.subprocess.run = real_run
assert raised
passed("a line in the home folder's listing that can't be read stops the backup, instead of the file being cleared")

rc, out = pb("forget", check_rc=0)
rc, st = pb("status", check_rc=0)
assert not st["chosen"] and complete("Disk2")
passed("forget stops backing up; the backups stay on the drive")
print(f"\n{count} passed\nALL PASSED")
PY

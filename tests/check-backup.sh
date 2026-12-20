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
(slow / "sync").write_text('#!/bin/sh\n[ -e "$HOME/../sync-fails" ] && { echo "sync: I/O error" >&2; exit 1; }\nexec /usr/bin/sync "$@"\n')
for t in ("findmnt", "sync"):
    (slow / t).chmod(0o755)
env = dict(os.environ, HOME=str(home), USER="tester", PRIME_BACKUP_MEDIA=str(media),
           PATH=f"{slow}:{os.environ['PATH']}")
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
    if any(latest.rglob(".~tmp~")):
        break
    time.sleep(.01)
rc, out = pb("stop")
res = json.loads(p.communicate(timeout=60)[0])
assert res["result"] == "cancelled", res
assert tree(latest) == was and not any(latest.rglob(".~tmp~"))
passed("exFAT single copy: Stop mid-backup leaves it exactly as it was — the deleted file and the old letter still there")
shutil.rmtree(bulk)
pb("now", check_rc=0)
assert not (latest / "Documents/new.txt").exists() and "version three" in (latest / "Documents/letter.txt").read_text()
passed("exFAT single copy: a finished backup brings it up to date")
subprocess.run(["umount", str(stick)], check=True)
pb("choose", str(media / "Disk2"), check_rc=0)

rc, out = pb("forget", check_rc=0)
rc, st = pb("status", check_rc=0)
assert not st["chosen"] and complete("Disk2")
passed("forget stops backing up; the backups stay on the drive")
print(f"\n{count} passed\nALL PASSED")
PY

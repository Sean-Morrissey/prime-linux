#!/usr/bin/env bash
# Storage & Backup in Settings, clicked for real in Xvfb inside an unprivileged user +
# mount namespace: the "drives" are real small filesystems mounted there, so backups,
# a read-only drive and unplugging are real, and nothing on this machine is mounted.
# Every result is read from the drive itself. Real USB drives (exFAT and ext4), udisks2
# and hot-unplug are proven in tests/vm/backup/.
#   bash tests/check-settings-storage.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
command -v rsync >/dev/null || { echo "SKIP: rsync isn't installed"; exit 0; }
unshare -rm true 2>/dev/null || { echo "SKIP: user namespaces aren't available"; exit 0; }
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
trap 'remove_test_dir "$tmp"' EXIT
mkdir -p "$tmp/home/.config/hypr" "$tmp/home/Documents" "$tmp/run" "$tmp/media/USB" "$tmp/media/Locked" && chmod 700 "$tmp/run"
: > "$tmp/home/.config/hypr/hyprland.conf"
# rsync at a steady 300 kB/s, so Stop always lands while a backup is still copying
mkdir -p "$tmp/bin" && printf '#!/bin/sh\nexec /usr/bin/rsync --bwlimit=300 "$@"\n' > "$tmp/bin/rsync" && chmod +x "$tmp/bin/rsync"
# a disk that can't keep File History (not btrfs): the same answer on any machine running this
printf '#!/bin/sh\n[ "$1" = status ] && printf "info\\tFile History isn'"'"'t possible on this disk\\t\\n"\nexit 0\n' > "$tmp/bin/prime-file-history"
chmod +x "$tmp/bin/prime-file-history"
printf 'Dear Sam,\nversion one\n' > "$tmp/home/Documents/letter.txt"
unshare -rm env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp/home" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_BACKUP_MEDIA="$tmp/media" GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none \
    LANG=C.UTF-8 timeout 240 sh -c '
      mount -t tmpfs -o size=64m tmpfs "$1/media/USB" &&
      mount -t tmpfs -o size=4m,ro tmpfs "$1/media/Locked" &&
      exec dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "$1" "$2"' _ "$tmp" "${1:-}" <<'PY'
import faulthandler, html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
faulthandler.dump_traceback_later(220, exit=True)
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

tmp = Path(sys.argv[1])
home, media = tmp / "home", tmp / "media"
save_dir = Path(sys.argv[2]) if sys.argv[2] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0
store = media / "USB/Prime Backups" / f"tester@{os.uname().nodename}"

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()

def wait(until, seconds=10):
    ctx = GLib.MainContext.default()
    end = time.monotonic() + seconds
    while not until():
        assert time.monotonic() < end, "No GUI response"
        ctx.iteration(False)
        time.sleep(.005)

def settle(s=.3):
    end = time.monotonic() + s
    wait(lambda: time.monotonic() > end)

def capture(widget, name):
    if not save_dir:
        return
    toasts = getattr(widget, "toasts", None)
    if toasts is not None and hasattr(toasts, "dismiss_all"):
        toasts.dismiss_all()
    settle(.6)
    snap = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
    widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(save_dir / (name + ".png")))

def complete():
    return sorted(p for p in store.iterdir() if p.name[:2] == "20") if store.exists() else []

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeStorageUI")
scope = settings["gui"].__globals__
launched = []

def audit(win):
    win.set_default_size(1080, 1250)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), real_toast(text))[1]
    page = lambda: win.content_view.get_content()
    def rows(root=None):
        found = {}
        for w in walk(root or page()):
            if isinstance(w, Adw.PreferencesRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def row(title):
        return rows()[title][0]
    def sub(title):
        return html.unescape(row(title).get_subtitle() or "")
    def buttons(r):
        return [w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label()]
    def button(r, label=None):
        return next(b for b in buttons(r) if label is None or b.get_label() == label)
    def window_titled(title):
        wait(lambda: any(w.get_visible() and w.get_title() == title for w in Gtk.Window.list_toplevels()), 5)
        return next(w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title)
    def show():
        win.show("storage")
        settle(.3)

    # ── disks, and nothing chosen yet ────────────────────────────────────
    show()
    r = rows()
    assert "This computer" in r and "USB" in r and "Locked" in r, sorted(r)
    assert sub("USB") == "67 MB free of 67 MB", sub("USB")
    passed("Disks lists this computer and each mounted drive with its own size")
    assert sub("Backup drive") == "Not chosen yet" and not button(row("Back up now"), "Back up now").get_sensitive()
    assert sub("Open a backup") == "No backups yet" and not button(row("Open a backup")).get_sensitive()
    assert "Back up automatically" not in r and "Stop using this drive" not in r
    passed("with no drive chosen: Back up now and Open are off, and it says why")
    fh = html.unescape(next(g for g in walk(page()) if isinstance(g, Adw.PreferencesGroup)
                            and g.get_title() == "File History").get_description())
    assert "not a backup" in fh and "System snapshots" in r and "not your files" in sub("System snapshots")
    assert "File History isn't available on this disk" in [html.unescape(w.get_title()) for w in walk(page())
                                                             if isinstance(w, Adw.ActionRow)]
    assert not [w for w in walk(page()) if isinstance(w, Adw.ActionRow) and w.get_title() == "Get a file back"]
    passed("File History says it is not a backup, and system snapshots say they undo the system, not files; "
           "on a disk that can't keep it, one row says so and there's no dead Get a file back")
    capture(win, "storage-page")

    # Both retention profiles use the root-owned helper. The dialog must
    # explain the loss of older versions before an administrator is prompted.
    actions = []
    original_sh = scope["sh"]
    def read_history(*args, **kw):
        if args[0] == "prime-file-history":
            return "ok\tOn" if args[1] == "status" else "extended"
        return original_sh(*args, **kw)

    with patch.dict(scope, {"sh": read_history, "act": lambda *args, **kw: (actions.append(args) or True, "")}):
        show()
        assert "12 hourly" in sub("Snapshots to keep")
        button(row("Snapshots to keep"), "Keep fewer…").emit("clicked")
        settle(.2)
        dialog = next(w for w in walk(win) if isinstance(w, Adw.AlertDialog))
        assert "4 hourly" in dialog.get_body() and "permanently remove" in dialog.get_body()
        assert dialog.get_default_response() == "cancel" and not actions
        button(dialog, "Keep fewer").emit("clicked")
        wait(lambda: bool(actions))
        assert actions == [("pkexec", "/usr/local/lib/prime-linux/prime-file-history", "retention", "compact")]
        settle(.4)
        passed("File History shows its schedule and asks before shortening it for all accounts")
    show()

    # ── choosing a drive ─────────────────────────────────────────────────
    button(row("Backup drive")).emit("clicked")
    d = window_titled("Back up to")
    picks = {html.unescape(x.get_title()): x for x in walk(d.group) if isinstance(x, Adw.ActionRow) and hasattr(x, "drive")}
    assert set(picks) == {"USB", "Locked"}, set(picks)
    assert picks["USB"].get_sensitive() and "keeps past versions" in html.unescape(picks["USB"].get_subtitle())
    assert not picks["Locked"].get_sensitive() and "read-only" in html.unescape(picks["Locked"].get_subtitle())
    passed("the drive list offers USB (keeps versions) and shows the read-only drive as unusable, with why")
    capture(d, "storage-choose")
    picks["USB"].emit("activated")
    wait(lambda: toasts, 5)
    settle(.3)
    assert toasts[-1] == "Backing up to USB" and (media / "USB/Prime Backups/.prime-backup-id").exists()
    assert sub("Backup drive").startswith("USB · ") and "free" in sub("Backup drive")
    assert "Back up automatically" in rows() and row("Back up automatically").get_active()
    passed("choosing USB marks the drive; the page shows it with its free space and hourly backups on")

    # ── back up now ──────────────────────────────────────────────────────
    toasts.clear()
    button(row("Back up now"), "Back up now").emit("clicked")
    wait(lambda: "Backed up" in toasts, 30)
    assert len(complete()) == 1 and (complete()[0] / "Documents/letter.txt").read_text().endswith("version one\n")
    settle(.3)
    assert sub("Back up now").startswith("Last backup: Today at "), sub("Back up now")
    assert button(row("Open a backup")).get_sensitive()
    passed("Back up now: the backup is on the drive with the letter in it, and the page says Today at …")

    # ── open a backup to get a file back ─────────────────────────────────
    (home / "Documents/letter.txt").write_text("ruined\n")
    button(row("Open a backup")).emit("clicked")
    p = window_titled("Open a backup")
    items = [x for x in walk(p.group) if isinstance(x, Adw.ActionRow) and hasattr(x, "backup")]
    assert len(items) == 1 and html.unescape(items[0].get_title()).startswith("Today at ")
    items[0].emit("activated")
    settle(.2)
    assert launched and launched[-1][:2] == ("gio", "open"), launched
    opened = Path(launched[-1][2])
    assert (opened / "Documents/letter.txt").read_text().endswith("version one\n")
    passed("Open a backup › Today opens that backup in Files, where the letter is as it was")

    # ── stop a backup ────────────────────────────────────────────────────
    bulk = home / "Bulk"
    bulk.mkdir()
    for i in range(2000):
        (bulk / f"f{i:05}.txt").write_text("x" * 1000)
    time.sleep(1.1)
    show()
    toasts.clear()
    button(row("Back up now"), "Back up now").emit("clicked")
    wait(lambda: (store / ".in-progress").exists(), 20)
    settle(.2)
    assert button(row("Back up now"), "Stop").get_visible() and sub("Back up now").startswith("Backing up… ")
    passed("while backing up, the row says so with progress and a Stop button")
    capture(win, "storage-running")
    button(row("Back up now"), "Stop").emit("clicked")
    wait(lambda: not (store / ".in-progress").exists(), 20)
    settle(.5)
    st_ = json.loads((home / ".local/state/prime/backup-state.json").read_text())
    assert len(complete()) == 1 and "stopped" in sub("Back up now"), (sub("Back up now"), len(complete()), st_)
    passed("Stop: the half-made backup is gone, the earlier one is kept, and the row says it stopped")

    # ── the drive unplugged ──────────────────────────────────────────────
    subprocess.run(["umount", "-l", str(media / "USB")], check=True)
    show()
    assert sub("Backup drive") == "USB isn't plugged in", sub("Backup drive")
    assert not button(row("Back up now"), "Back up now").get_sensitive()
    assert sub("Open a backup") == "Plug in the backup drive to see its backups"
    passed("unplugged: the page says USB isn't plugged in, and Back up now and Open are off")
    capture(win, "storage-unplugged")

    # ── automatic, stop using, the other pages ───────────────────────────
    row("Back up automatically").set_active(False)
    settle(.3)
    assert json.loads((home / ".config/prime/backup.json").read_text())["auto"] is False
    passed("Back up automatically off is saved for the hourly timer")
    button(row("Stop using this drive")).emit("clicked")
    settle(.2)
    dialog = next(w for w in walk(win) if isinstance(w, Adw.AlertDialog))
    dialog.emit("response", "yes")
    settle(.4)
    assert not (home / ".config/prime/backup.json").exists() and sub("Backup drive") == "Not chosen yet"
    passed("Stop using this drive asks first, then forgets it")
    show()
    button(row("System snapshots")).emit("clicked")
    settle(.3)
    assert win.content.get_title() == "Updates", win.content.get_title()
    passed("System snapshots › Show goes to the Updates page")
    for query, title in (("time machine", "Back up now"), ("restore", "Open a backup"),
                         ("usb backup", "Backup drive"), ("deleted file", "File History isn't available on this disk")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, \
            f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()

errors = []
def exercise(app):
    try:
        audit(app.get_active_window())
    except Exception:
        traceback.print_exc()
        errors.append(True)
    finally:
        app.quit()
    return False

run = Adw.Application.run
def launch(app, args):
    GLib.timeout_add(300, exercise, app)
    return run(app, args)
real_statvfs = os.statvfs
def statvfs(path):      # this machine's own disk is shown with made-up sizes (screenshots)
    st = real_statvfs(path)
    if os.path.realpath(path) != "/":
        return st
    return os.statvfs_result((4096, 4096, 122070312, 29296875, 29296875) + tuple(st)[5:])
with patch.object(Adw.Application, "run", launch), patch.object(os, "statvfs", statvfs), \
     patch.dict(scope, {"launch": lambda *a: launched.append(a)}):
    assert settings["gui"]() == 0
assert not errors
print(f"\n{count} passed\nALL PASSED")
PY

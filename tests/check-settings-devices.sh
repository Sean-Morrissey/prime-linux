#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Printers and Camera & Microphone in Settings, used for real in Xvfb against a
# stand-in CUPS (lpstat, lpoptions, lp, cancel, driverless keep their state in
# files), a made-up /sys and /proc with one camera, and a stand-in PipeWire.
# Printers: the list, the default, a test page, a job cancelled, printers found
# on the network and Add/Remove handed to prime-printer; none yet, nothing
# found, CUPS missing, and printer finding (Avahi) switched off. Camera: the camera, the app using it, the test app;
# none plugged in. Microphone: chosen, switched back on when muted, and the
# five-second test. Nothing on this desktop changes.
# Real CUPS with a network printer: tests/vm/pages/printers.sh.
#   bash tests/check-settings-devices.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'fusermount3 -uz "$tmp/run/doc" 2>/dev/null || fusermount -uz "$tmp/run/doc" 2>/dev/null || true; rm -rf "$tmp" 2>/dev/null || { sleep 1; rm -rf "$tmp" 2>/dev/null; } || true' EXIT   # the document portal's mount can outlive the session
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" "$tmp/cups" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"
# one camera (and its metadata node), and an app holding it open
S="$tmp/sysroot"
mkdir -p "$S/sys/class/video4linux/video0" "$S/sys/class/video4linux/video1" "$S/proc/4242/fd"
echo "Example HD Webcam" > "$S/sys/class/video4linux/video0/name"; echo 0 > "$S/sys/class/video4linux/video0/index"
echo "Example HD Webcam" > "$S/sys/class/video4linux/video1/name"; echo 1 > "$S/sys/class/video4linux/video1/index"
ln -s /dev/video0 "$S/proc/4242/fd/3"; echo "zoom" > "$S/proc/4242/comm"
printf 'Office_Laser\nHallway_Inkjet\n' > "$tmp/cups/printers"; echo Office_Laser > "$tmp/cups/default"
echo "Hallway_Inkjet-17 tester 1024 Fri 19 Dec 2026" > "$tmp/cups/jobs"
printf 'ipp://Studio%%20Photo%%20Printer._ipp._tcp.local/\nipps://Hallway_Inkjet._ipps._tcp.local/\n' > "$tmp/cups/nearby"

stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub notify-send ':'
stub swaync-client ':'
stub pkill 'echo "pkill $*" >> "$HOME/leak.log"'
stub hyprctl 'case "$*" in version*) echo "{\"tag\":\"v0.56.0\"}" ;; *) echo "hyprctl $*" >> "$HOME/leak.log" ;; esac'
# services: only Avahi exists here; the password prompt runs this checkout's prime-security as the installed one
stub systemctl 'case "$*" in
  "is-active --quiet avahi-daemon.service") [ -e "$HOME/avahi-on" ] ;;
  is-*) exit 1 ;;
  "enable --now avahi-daemon.service") touch "$HOME/avahi-on" ;;
  *) echo "systemctl $*" >> "$HOME/leak.log" ;;
esac'
stub pacman 'case "$1" in -Qq) exit 0 ;; *) echo "pacman $*" >> "$HOME/leak.log" ;; esac'
stub pkexec 'echo "pkexec $*" >> "$HOME/pkexec.log"
[ "$1" = /usr/local/lib/prime-linux/prime-security ] && { shift; set -- "$PRIME_LAYER_BIN/prime-security" "$@"; }
PRIME_TEST_ALLOW_NONROOT=1 exec "$@"'
printf 'passwd: files\nhosts: mymachines resolve [!UNAVAIL=return] files myhostname dns\n' > "$tmp/nsswitch.conf"
C='C="$HOME/cups"'
stub lpstat "$C"'; case "$1" in
  -p) while read -r p; do echo "printer $p is idle.  enabled since Fri 19 Dec 2026"; done < "$C/printers" ;;
  -d) if [ -s "$C/default" ]; then echo "system default destination: $(cat "$C/default")"; else echo "no system default destination"; fi ;;
  -o) cat "$C/jobs" ;;
esac'
stub lpoptions "$C"'; [ "$1" = -d ] && echo "$2" > "$C/default"; echo "lpoptions $*" >> "$C/log"'
stub lp "$C"'; echo "lp $*" >> "$C/log"; echo "request id is $2-18 (1 file(s))"'
stub cancel "$C"'; echo "cancel $*" >> "$C/log"; grep -v "^$1 " "$C/jobs" > "$C/jobs.new"; mv "$C/jobs.new" "$C/jobs"'
stub driverless "$C"'; sleep 1; cat "$C/nearby"'
stub snapshot ':'
stub wpctl 'case "$1" in
  status) if [ -e "$HOME/no-mics" ]; then printf "Audio\n ├─ Devices:\n ├─ Sinks:\n │  *   52. Example Speakers  [vol: 0.50]\n ├─ Sources:\n ├─ Filters:\n └─ Streams:\nVideo\n"; exit 0; fi
          cat <<W
Audio
 ├─ Devices:
 │      41. Example Audio                         [alsa]
 ├─ Sinks:
 │  *   52. Example Speakers                      [vol: 0.50]
 ├─ Sources:
 │  *   53. Example Headset Microphone            [vol: 0.80]
 │      54. Example Webcam Microphone             [vol: 0.80]
 ├─ Filters:
 └─ Streams:
Video
W
  ;;
  get-volume) [ -e "$HOME/muted" ] && echo "Volume: 0.80 [MUTED]" || echo "Volume: 0.80" ;;
  set-mute) [ "$3" = 0 ] && rm -f "$HOME/muted"; echo "wpctl $*" >> "$HOME/audio.log" ;;
  *) echo "wpctl $*" >> "$HOME/audio.log" ;;
esac'
# pw-record: sound until stopped; rec-empty: it records nothing; rec-fails: it ends at once in an error
stub pw-record 'echo "pw-record $*" >> "$HOME/audio.log"; f="${@: -1}"
[ -e "$HOME/rec-fails" ] && { echo "error: no source" >&2; exit 1; }
[ -e "$HOME/rec-empty" ] && { : > "$f"; exec sleep 30; }
head -c 32044 /dev/zero > "$f"; exec sleep 30'   # like pw-record: records until told to stop
stub pw-play 'echo "pw-play $*" >> "$HOME/audio.log"'

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" PRIME_SYS_ROOT="$S" \
    PRIME_NSSWITCH="$tmp/nsswitch.conf" PRIME_LAYER_BIN="$PWD/layer/bin" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 TZ=UTC \
    timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1400x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, os, runpy, sys, time, traceback
faulthandler.dump_traceback_later(220, exit=True)
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
cups = home / "cups"
sysroot = Path(os.environ["PRIME_SYS_ROOT"])
save_dir = Path(sys.argv[1]) if sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0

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

def wait(until, seconds=15):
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

def log(p):
    return p.read_text() if p.exists() else ""

launched = []
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeDevicesUI")
g = settings["gui"].__globals__
g["launch"] = lambda *a: launched.append(list(a))

def audit(win):
    Gtk.Settings.get_default().props.gtk_icon_theme_name = "Papirus-Dark"   # the theme Prime ships
    win.set_default_size(1080, 1100)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), real_toast(text))[1]
    page = lambda: win.content_view.get_content()
    def rows(root=None):
        found = {}
        for w in walk(root or page()):
            if isinstance(w, Adw.PreferencesRow) and w.get_visible():
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    row = lambda t, root=None: rows(root)[t][0]
    sub = lambda t, root=None: html.unescape(row(t, root).get_subtitle() or "")
    def groups():
        return {html.unescape(w.get_title()): w for w in walk(page())
                if isinstance(w, Adw.PreferencesGroup) and w.get_title()}
    def labels(t, root=None):
        return [w.get_label() for w in walk(row(t, root)) if isinstance(w, Gtk.Button) and w.get_label()]
    def press(t, label, root=None):
        next(w for w in walk(row(t, root)) if isinstance(w, Gtk.Button) and w.get_label() == label).emit("clicked")
    def picked(t):
        r = row(t)
        return r.get_model().get_string(r.get_selected())
    def pick(t, label):
        m = row(t).get_model()
        row(t).set_selected([m.get_string(i) for i in range(m.get_n_items())].index(label))
    def show(pid):
        win.show(pid)
        settle(.4)
    def until_toast(text, seconds=15):
        wait(lambda: any(text in t for t in toasts), seconds)
        settle(.3)

    # ── Printers ────────────────────────────────────────────────────────────
    show("printers")
    assert "Finding printers is switched off" in rows(groups()["Printers on your network"])
    press("Finding printers is switched off", "Switch on")
    until_toast("Finding printers is on")
    assert "pkexec /usr/local/lib/prime-linux/prime-security discovery" in log(home / "pkexec.log")
    nss = log(home / "nsswitch.conf")
    assert "hosts: mymachines mdns_minimal [NOTFOUND=return] resolve [!UNAVAIL=return] files myhostname dns" in nss, nss
    assert (home / "avahi-on").exists() and "Finding printers is switched off" not in rows()
    passed("printer finding off: a row says so; Switch on (password) starts Avahi and adds printer.local names "
           "to nsswitch.conf the Arch way; the row goes")
    yours = rows(groups()["Your printers"])
    assert list(yours) == ["Office Laser", "Hallway Inkjet"], list(yours)
    assert sub("Office Laser").startswith("Default printer · Ready") and sub("Hallway Inkjet") == "Ready"
    assert labels("Office Laser")[0] != "Make default" and labels("Hallway Inkjet")[0] == "Make default"
    passed("Your printers: each by its name in words, the default one says so, both Ready")
    capture(win, "printers")
    press("Hallway Inkjet", "Make default")
    settle(.4)
    assert log(cups / "default").strip() == "Hallway_Inkjet" and sub("Hallway Inkjet").startswith("Default printer")
    passed("Make default: CUPS's default is now Hallway_Inkjet, and the page reads it back")
    if os.path.exists("/usr/share/cups/data/testprint") or os.path.exists("/usr/share/cups/data/default-testpage.pdf"):
        press("Office Laser", "Test page")
        until_toast("Test page sent to Office Laser")
        assert "lp -d Office_Laser /usr/share/cups/data/" in log(cups / "log")
        passed("Test page: CUPS's own test page sent to that printer")
    jobs = rows(groups()["Printing now"])
    assert "Hallway Inkjet" in jobs and sub("Hallway Inkjet", groups()["Printing now"]) == "Job 17"
    press("Hallway Inkjet", "Cancel", groups()["Printing now"])
    settle(.4)
    assert "cancel Hallway_Inkjet-17" in log(cups / "log") and "Nothing waiting to print" in rows()
    passed("Printing now: a waiting job by printer and number; Cancel cancels it and the queue reads empty")
    press("Hallway Inkjet", "Remove", groups()["Your printers"])
    assert launched[-1] == ["prime-printer", "remove", "Hallway_Inkjet"], launched[-1]
    press("Find printers", "Find")
    wait(lambda: "Studio Photo Printer" in rows(groups()["Printers on your network"]), 15)
    assert "Hallway Inkjet" not in rows(groups()["Printers on your network"]), "an added printer offered again"
    assert sub("Studio Photo Printer") == "Studio%20Photo%20Printer._ipp._tcp.local"
    press("Studio Photo Printer", "Add")
    assert launched[-1] == ["prime-printer", "add", "Studio_Photo_Printer", "ipp://Studio%20Photo%20Printer._ipp._tcp.local/"], launched[-1]
    passed("Find printers: a new network printer offered (one already added isn't); Add and Remove go to "
           "prime-printer, which asks for the password in its own window")
    capture(win, "printers-found")
    (cups / "printers").write_text(""); (cups / "default").write_text(""); (cups / "nearby").write_text("")
    show("printers")
    assert "No printers yet" in rows()
    press("Find printers", "Find")
    wait(lambda: "None found" in rows(), 15)
    assert "same Wi-Fi" in sub("None found")
    passed("no printers, none found: says so, and what to check")
    real_has = g["has"]
    g["has"] = lambda c: c != "lpstat" and real_has(c)
    show("printers")
    assert "Printing" in rows() and sub("Printing") == "Not on this computer"
    g["has"] = real_has
    passed("CUPS missing: 'Printing — Not on this computer', no broken list")

    # ── Camera & Microphone ─────────────────────────────────────────────────
    show("camera")
    cam = rows(groups()["Camera"])
    assert list(cam).count("Example HD Webcam") == 1 and len(cam["Example HD Webcam"]) == 1, list(cam)
    assert sub("In use right now") == "zoom" and "in use right now" in html.unescape(groups()["Camera"].get_description())
    press("Test the camera", "Test")
    assert launched[-1] == ["snapshot"]
    passed("Camera: one row per camera (not its metadata node), the app using it by name, Test opens the camera app")
    assert picked("Microphone") == "Example Headset Microphone"
    pick("Microphone", "Example Webcam Microphone")
    settle(.3)
    assert "wpctl set-default 54" in log(home / "audio.log")
    passed("Microphone: the default one chosen; picking another sets it as PipeWire's default")
    (home / "muted").touch()
    show("camera")
    press("The microphone is off", "Switch on")
    settle(.4)
    assert "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0" in log(home / "audio.log") and "The microphone is off" not in rows()
    passed("a muted microphone: a row says nobody can hear you; Switch on unmutes it and the row goes")
    toasts.clear()
    recs = log(home / "audio.log").count("pw-record ")
    rec_btn = next(w for w in walk(row("Test the microphone")) if isinstance(w, Gtk.Button))
    press("Test the microphone", "Record")
    settle(.3)
    # the prompt to speak comes first, while it records; Record can't start a second one
    assert toasts and "say something" in toasts[0] and not any("Working on it" in t for t in toasts), toasts
    assert rec_btn.get_label() == "Recording…" and not rec_btn.get_sensitive(), (rec_btn.get_label(), rec_btn.get_sensitive())
    rec_btn.emit("clicked")
    settle(.3)
    assert log(home / "audio.log").count("pw-record ") == recs + 1
    # leaving the page and coming back mid-test: still one test, and the new page says so
    show("sound"); show("camera")
    rec_btn = next(w for w in walk(row("Test the microphone")) if isinstance(w, Gtk.Button))
    assert not rec_btn.get_sensitive() and rec_btn.get_label() in ("Recording…", "Playing…"), rec_btn.get_label()
    rec_btn.emit("clicked")
    settle(.3)
    assert log(home / "audio.log").count("pw-record ") == recs + 1
    until_toast("That's how you sound", 20)
    assert rec_btn.get_label() == "Record" and rec_btn.get_sensitive()
    passed("Test the microphone: 'say something' shows as it starts recording; Record waits, saying Recording…, until it's done")
    a = log(home / "audio.log")
    assert "pw-record " in a and "pw-play " in a and a.index("pw-record") < a.index("pw-play")
    assert not list(Path(os.environ["XDG_RUNTIME_DIR"]).glob("prime-mic-test*"))
    passed("Test the microphone: records, plays it back, says so, and leaves no recording behind")
    for marker, what in (("rec-empty", "records nothing"), ("rec-fails", "ends in an error")):
        toasts.clear()
        (home / marker).touch()
        before = log(home / "audio.log").count("pw-play")
        press("Test the microphone", "Record")
        until_toast("The microphone test didn't work", 20)
        (home / marker).unlink()
        assert not any("That's how you sound" in t for t in toasts), (what, toasts)
        assert log(home / "audio.log").count("pw-play") == before, what
        assert not list(Path(os.environ["XDG_RUNTIME_DIR"]).glob("prime-mic-test*"))
        passed(f"Test the microphone: a recorder that {what} is never called a success, and nothing is played")
    (home / "no-mics").touch()
    show("camera")
    assert "Test the microphone" not in rows() and "No microphone found" in rows(), list(rows())
    show("sound")
    assert "No microphone found" in rows()
    (home / "no-mics").unlink()
    passed("no microphone: Camera hides Record and says so, as Sound does")
    capture(win, "camera")
    import shutil
    shutil.rmtree(sysroot / "sys/class/video4linux")
    show("camera")
    assert "No camera found" in rows() and "In use right now" not in rows() and "Test the camera" not in rows()
    passed("no camera: says a USB one shows up when plugged in; no test button, no 'in use'")

    assert not (home / "leak.log").exists(), (home / "leak.log").read_text()
    passed("nothing on this machine was asked to change")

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
with patch.object(Adw.Application, "run", launch):
    assert settings["gui"]() == 0
assert not errors
print(f"\n{count} passed\nALL PASSED")
PY

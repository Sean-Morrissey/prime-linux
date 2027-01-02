#!/usr/bin/env bash
# Notifications in Settings, against the real notification daemon.
#
# A private D-Bus session, a headless sway output and the real swaync — started
# through prime-notifications --exec-daemon, the same way the session starts it —
# so delivery and suppression are measured on that output: a notification that
# should pop up has to change the picture, and one that should stay quiet must
# not. What waits in the centre is read from swaync itself. Settings runs in
# Xvfb and is clicked like a person would. Nothing reaches the real desktop:
# the bus, the screen, HOME and the daemon are all this test's own.
#   bash tests/check-settings-notifications.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
for need in sway swaync swaync-client grim notify-send xvfb-run dbus-run-session; do
    command -v "$need" >/dev/null || { echo "SKIP: $need is not installed"; exit 0; }
done
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
cleanup() {
    [ -f "$tmp/pids" ] && while read -r p; do kill "$p" 2>/dev/null || true; done < "$tmp/pids"
    remove_test_dir "$tmp"
}
trap cleanup EXIT
mkdir -p "$tmp"/{home/.config/hypr,run,shots}
chmod 700 "$tmp/run"
: > "$tmp/home/.config/hypr/hyprland.conf"
shots="${1:-}"
printf 'output HEADLESS-1 mode 1280x800\nxwayland disable\n' > "$tmp/sway.conf"

cat > "$tmp/inner.sh" <<'INNER'
set -u
tmp="$1"; shots="$2"; repo="$3"
sway -c "$tmp/sway.conf" > "$tmp/sway.log" 2>&1 &
echo $! >> "$tmp/pids"
for _ in $(seq 1 100); do
    sock=$(cd "$XDG_RUNTIME_DIR" && ls 2>/dev/null | grep -E '^wayland-[0-9]+$' | head -1)
    [ -n "$sock" ] && break; sleep .1
done
[ -n "${sock:-}" ] || { echo "FAIL: headless sway did not start"; cat "$tmp/sway.log"; exit 1; }
sleep 1   # the output exists a moment after the socket
export WAYLAND_DISPLAY="$sock"
"$repo/layer/bin/prime-notifications" --exec-daemon > "$tmp/swaync.log" 2>&1 &
echo $! >> "$tmp/pids"
# Wait by asking the bus who owns the name. Asking swaync itself would make
# D-Bus start a second copy of it, one that has no screen and no Prime config.
owned() {
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.erikreider.swaync.cc 2>/dev/null | grep -q true
}
for _ in $(seq 1 100); do owned && break; sleep .1; done
owned || { echo "FAIL: swaync did not start (display $WAYLAND_DISPLAY)"; ls -la "$XDG_RUNTIME_DIR"; echo "--- swaync:"; cat "$tmp/swaync.log"; echo "--- sway:"; tail -20 "$tmp/sway.log"; exit 1; }
# Settings draws on Xvfb; swaync must stay on the headless Wayland output.
GDK_BACKEND=x11 xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B "$tmp/drive.py" "$shots"
INNER

cat > "$tmp/drive.py" <<'PY'
import html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
save_dir = Path(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
tmp = Path(os.environ["PRIME_TEST_TMP"])
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def cli(*args, timeout=5):
    r = subprocess.run(["swaync-client", *args], capture_output=True, text=True, timeout=timeout)
    return r.stdout.strip()

def dnd():
    return cli("-D") == "true"

def waiting():
    return int(cli("-c") or 0)

def screen():
    """The headless output, as raw RGB: only notification popups are ever drawn there."""
    out = tmp / "frame.ppm"
    subprocess.run(["grim", "-t", "ppm", str(out)], check=True, timeout=10)
    data = out.read_bytes()
    return data[data.index(b"255\n") + 4:]

def lit(frame, base):
    step = 3 * 7   # every seventh pixel is plenty to see a popup
    return sum(1 for i in range(0, min(len(frame), len(base)) - 3, step) if frame[i:i+3] != base[i:i+3])

def clear():
    cli("-C")
    end = time.monotonic() + 3
    while time.monotonic() < end and lit(screen(), BASE) > 30:
        time.sleep(.1)

BASE = screen()

def probe(app, summary="Example message", should_pop=True, should_wait=True):
    """Send one notification and report what really happened to it."""
    clear()
    before = waiting()
    subprocess.run(["notify-send", "-a", app, summary, "Sent by the Settings notification test"],
                   check=True, timeout=10)
    popped = False
    end = time.monotonic() + (2.0 if should_pop else 1.6)
    while time.monotonic() < end:
        if lit(screen(), BASE) > 30:
            popped = True
            if should_pop:
                break
        time.sleep(.08)
    arrived = waiting() > before
    assert popped == should_pop, f"{app}: popped={popped}, expected {should_pop}"
    assert arrived == should_wait, f"{app}: waiting in the centre={arrived}, expected {should_wait}"
    return popped, arrived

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

def saved():
    try:
        return json.loads((home / ".config/prime/settings.json").read_text()).get("settings", {})
    except (OSError, ValueError):
        return {}

def apps():
    try:
        return json.loads((home / ".config/prime/notifications.json").read_text())["apps"]
    except (OSError, ValueError, KeyError):
        return {}

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeNotificationsUI")

def audit(win):
    win.set_default_size(1080, 1150)
    page = lambda: win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.PreferencesRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def show():
        win.show("notifications")
        settle(.2)

    # ── the daemon really is running on Prime's generated config ────────
    gen = home / ".config/prime/swaync.json"
    assert gen.exists(), "the daemon should have been started on the generated config"
    conf = json.loads(gen.read_text())
    assert "prime-seen" in conf.get("scripts", {}), conf.get("scripts")
    passed("the notification daemon starts on Prime's generated config")

    # ── an ordinary notification pops up and waits, and its app is noted ─
    probe("Chat Example", "Lunch?")
    probe("Mail Example", "New mail")
    wait(lambda: {"Chat Example", "Mail Example"} <= set(apps()), 8)
    passed("a notification pops up and waits in the centre")
    passed("each app that sends one is remembered, by name only")
    body = (home / ".config/prime/notifications.json").read_text()
    assert "Lunch" not in body and "New mail" not in body and "Sent by" not in body
    passed("nothing a notification said is kept")

    show()
    r = rows()
    for title in ("Do not disturb", "Focus", "Quiet hours", "Open the notification centre",
                  "Send a test notification", "Chat Example", "Mail Example"):
        assert title in r, f"missing {title!r}: {sorted(r)}"
    assert "Quiet hours start" not in r
    passed("the page lists both apps and every control, and no schedule rows yet")
    capture(win, "notifications-page")

    # ── Do not disturb: really silences, and really comes back ───────────
    r["Do not disturb"][0].set_active(True)
    wait(dnd, 8)
    probe("Chat Example", should_pop=False, should_wait=True)
    passed("do not disturb stops pop-ups; the notification still waits in the centre")
    show()
    rows()["Do not disturb"][0].set_active(False)
    wait(lambda: not dnd(), 8)
    probe("Chat Example")
    passed("turning it off lets notifications pop up again")

    # ── per app: centre only, and off ────────────────────────────────────
    show()
    rows()["Mail Example"][0].set_selected(2)     # Centre only
    wait(lambda: apps().get("Mail Example", {}).get("state") == "quiet", 10)
    probe("Mail Example", should_pop=False, should_wait=True)
    probe("Chat Example")
    passed("“Centre only” keeps one app from popping up, and only that app")
    show()
    rows()["Mail Example"][0].set_selected(3)     # Off
    wait(lambda: apps().get("Mail Example", {}).get("state") == "off", 10)
    probe("Mail Example", should_pop=False, should_wait=False)
    passed("“Off” stops an app's notifications arriving at all")

    # ── Focus: only the chosen app gets through ──────────────────────────
    show()
    rows()["Chat Example"][0].set_selected(1)     # Even in Focus
    wait(lambda: apps().get("Chat Example", {}).get("state") == "focus", 10)
    show()
    rows()["Focus"][0].set_active(True)
    wait(lambda: saved().get("focus") == "on", 15)
    wait(lambda: "prime-focus-rest" in json.loads(gen.read_text()).get("notification-visibility", {}), 10)
    time.sleep(.5)   # the daemon rereads its config
    probe("Chat Example")
    probe("Weather Example", should_pop=False, should_wait=True)
    passed("with Focus on, the chosen app still pops up")
    passed("with Focus on, every other app waits quietly in the centre")
    show()
    capture(win, "notifications-focus")
    rows()["Focus"][0].set_active(False)
    wait(lambda: saved().get("focus") == "off", 15)
    time.sleep(.5)
    probe("Weather Example")
    passed("turning Focus off lets every app pop up again")

    # ── quiet hours: by the clock, across midnight, and by hand ─────────
    hour = time.localtime().tm_hour
    show()
    rows()["Quiet hours"][0].set_active(True)
    wait(lambda: saved().get("dnd_schedule") == "on", 15)
    wait(lambda: "Quiet hours start" in rows(), 10)
    passed("turning quiet hours on brings out the start and end hours")
    capture(win, "notifications-quiet-hours")

    def set_hours(start, end):
        show()
        rows()["Quiet hours start"][0].set_selected(start)
        wait(lambda: int(saved().get("dnd_from", 22)) == start, 15)
        show()
        rows()["Quiet hours end"][0].set_selected(end)
        wait(lambda: int(saved().get("dnd_to", 7)) == end, 15)

    tick = lambda: subprocess.run(["layer/bin/prime-notifications", "--quiet-hours-tick"],
                                  check=True, timeout=30)
    # A window that started yesterday evening and runs past midnight into now.
    set_hours((hour - 2) % 24, (hour + 1) % 24)
    wait(dnd, 10)
    passed("inside quiet hours, do not disturb turns itself on")
    probe("Weather Example", should_pop=False, should_wait=True)
    passed("…and notifications really stop popping up")

    # Turning it off by hand during quiet hours must stick past the next tick.
    show()
    rows()["Do not disturb"][0].set_active(False)
    wait(lambda: not dnd(), 8)
    tick(); tick()
    assert not dnd(), "do not disturb came back after it was turned off by hand"
    passed("turning do not disturb off by hand during quiet hours stays off")

    # Hours moved away from now: the quiet the schedule started is ended.
    set_hours((hour + 1) % 24, (hour + 3) % 24)
    tick()
    assert not dnd()
    probe("Weather Example")
    passed("outside quiet hours, notifications pop up")

    # Do not disturb turned on by hand outside quiet hours is not undone.
    show()
    rows()["Do not disturb"][0].set_active(True)
    wait(dnd, 8)
    tick(); tick()
    assert dnd(), "quiet hours switched off a do not disturb turned on by hand"
    passed("do not disturb turned on by hand outside quiet hours is left alone")
    show()
    rows()["Do not disturb"][0].set_active(False)
    wait(lambda: not dnd(), 8)

    # The schedule returns on its own: into quiet hours again, then out.
    set_hours((hour - 1) % 24, (hour + 2) % 24)
    wait(dnd, 10)
    set_hours((hour + 5) % 24, (hour + 6) % 24)
    wait(lambda: not dnd(), 10)
    passed("the schedule starts and ends do not disturb again on its own")

    # Turning quiet hours off during quiet hours ends that quiet.
    set_hours((hour - 1) % 24, (hour + 2) % 24)
    wait(dnd, 10)
    show()
    rows()["Quiet hours"][0].set_active(False)
    wait(lambda: saved().get("dnd_schedule") == "off", 15)
    wait(lambda: not dnd(), 10)
    wait(lambda: "Quiet hours start" not in rows(), 10)
    passed("turning quiet hours off ends the quiet it started and puts the hours away")

    # ── the test button, and readback after a daemon restart ─────────────
    show()
    clear()
    before = waiting()
    btn = next(w for w in walk(rows()["Send a test notification"][0]) if isinstance(w, Gtk.Button))
    btn.emit("clicked")
    end = time.monotonic() + 3
    while time.monotonic() < end and lit(screen(), BASE) <= 30:
        time.sleep(.08)
    assert lit(screen(), BASE) > 30 and waiting() > before
    passed("Send a test notification really shows one")
    time.sleep(.5)
    assert "Prime" not in apps(), "Prime's own notifications should not be listed per app"
    r = subprocess.run(["layer/bin/prime-notifications", "--set", "Prime", "off"], capture_output=True, timeout=20)
    assert r.returncode != 0 and "Prime" not in apps()
    passed("Prime's own warnings are not listed, and can't be switched off")
    if save_dir:
        subprocess.run(["grim", str(save_dir / "notifications-popup.png")], check=True, timeout=10)

    # Per-app choices survive the daemon being restarted from scratch.
    assert apps()["Mail Example"]["state"] == "off"
    conf = json.loads(gen.read_text())
    rule = conf["notification-visibility"].get("prime-app-Mail Example")
    assert rule and rule["state"] == "ignored", rule
    passed("each app's choice is written into the daemon's own rules")

    # Rules that would be wrong as a regular expression are matched literally.
    subprocess.run(["layer/bin/prime-notifications", "--set", "Odd (App) v1.2+", "quiet"], check=True, timeout=20)
    time.sleep(.5)
    probe("Odd (App) v1.2+", should_pop=False, should_wait=True)
    probe("Odd App v1.2", should_pop=True, should_wait=True)
    passed("app names with brackets and dots match only that app")

    # ── search reaches the new rows ──────────────────────────────────────
    show()
    for query, title in (("focus mode", "Focus"), ("notification schedule", "Quiet hours"),
                         ("test notification", "Send a test notification")):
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
with patch.object(Adw.Application, "run", launch):
    assert settings["gui"]() == 0
assert not errors
print(f"\n{count} passed\nALL PASSED")
PY

env -i PATH="$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" \
    XDG_CONFIG_HOME="$tmp/home/.config" PRIME_TEST_TMP="$tmp" \
    WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 XDG_CURRENT_DESKTOP=sway \
    GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 300 dbus-run-session -- bash "$tmp/inner.sh" "$tmp" "$shots" "$PWD" 2>&1 \
    | grep -v -e '^dbus-daemon\[' -e 'DRI3' -e '^\[LOG\]' -e 'portal' -e '^$'
exit "${PIPESTATUS[0]}"

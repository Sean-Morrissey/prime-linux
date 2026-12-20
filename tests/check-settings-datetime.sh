#!/usr/bin/env bash
# Date & Time in Settings, clicked for real in Xvfb against tests/fake-timedate.py, a
# timedated that keeps its own clock (this machine's never changes) and answers the
# way polkit would. Every result is read back from that service; the 24-hour format
# is read from the bar's merged config and the lock screen's theme file.
# The real timedated, polkit and clock are proven separately in tests/vm/datetime/.
#   bash tests/check-settings-datetime.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'fusermount3 -uz "$tmp/run/doc" 2>/dev/null || fusermount -uz "$tmp/run/doc" 2>/dev/null || true; rm -rf "$tmp" 2>/dev/null || { sleep 1; rm -rf "$tmp" 2>/dev/null; } || true' EXIT   # the document portal's mount can outlive the session
mkdir -p "$tmp/run" "$tmp/.config/hypr" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"   # the toolbox edits its own block in this file
env -i PATH="$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_TIMEDATE_BUS=session FAKE_TIMEDATE_LOG="$tmp/timedate.log" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 200 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import faulthandler, html, json, os, runpy, subprocess, sys, time, traceback, zoneinfo
faulthandler.dump_traceback_later(180, exit=True)   # a hang says where it is
from datetime import datetime, timedelta
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, Gtk, GLib

home = Path.home()
save_dir = Path(sys.argv[1]) if sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

fake = subprocess.Popen([sys.executable, "-B", "tests/fake-timedate.py"], stdout=subprocess.PIPE, text=True)
assert fake.stdout.readline().strip() == "ready"
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

def control(method, sig=None, *args):
    r = bus.call_sync("org.freedesktop.timedate1", "/test", "org.prime.FakeTimedate", method,
                      GLib.Variant(sig, args) if sig else None, None, Gio.DBusCallFlags.NONE, 5000, None)
    return r.unpack() if r is not None else None

def state():
    return json.loads(control("Dump")[0])

def calls():
    p = home / "timedate.log"
    return p.read_text().splitlines() if p.exists() else []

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

def bar_clock():
    out = subprocess.run(["layer/bin/prime-bar", "--print", "top"], capture_output=True, text=True, check=True).stdout
    return json.loads(out)["clock"]

LOCK_12H = 'cmd[update:1000] date +"%-I:%M"'   # Mac-style, no leading zero or AM/PM

def lock_time():
    for line in (home / ".config/prime/theme/hyprlock.conf").read_text().splitlines():
        if line.startswith("$prime_time"):
            return line.split("=", 1)[1].strip()
    return None

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeDatetimeUI")

def audit(win):
    win.set_default_size(1080, 1100)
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
    def button(r):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label())
    def window_titled(title):
        return next((w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title), None)
    def show():
        win.show("datetime")
        settle(.2)
    def first_row():
        return next(w for w in walk(page()) if isinstance(w, Adw.ActionRow))
    detroit = zoneinfo.ZoneInfo("America/Detroit")
    off = datetime.now(detroit).utcoffset().total_seconds() // 3600
    det_label = f"Detroit · United States · UTC−{int(-off)}"

    # ── the page reads the service ───────────────────────────────────────
    show()
    assert sub("Time zone") == det_label, sub("Time zone")
    passed(f"the time zone row reads the service: {det_label}")
    auto = row("Set the time automatically")
    assert auto.get_active() and sub("Set the time automatically") == "From the internet — in sync"
    passed("automatic time is on and says it is in sync")
    now_title = html.unescape(first_row().get_title())
    t = datetime.now(detroit)
    assert now_title in (t.strftime("%I:%M %p").lstrip("0"),
                         datetime.fromtimestamp(time.time() - 60, detroit).strftime("%I:%M %p").lstrip("0")), now_title
    assert "M" in now_title
    passed(f"the clock at the top shows the time in that zone, 12-hour by default ({now_title})")
    manual = row("Date and time")
    assert not manual.get_sensitive() and sub("Date and time") == "Turn off Set the time automatically to set it yourself"
    passed("setting the time by hand is locked, with the reason, while it is automatic")
    capture(win, "datetime-page")

    # ── automatic time off, refused and allowed ──────────────────────────
    control("Mode", "(s)", "deny")
    auto.set_active(False)
    wait(lambda: toasts, 5)
    settle(.1)
    assert state()["NTP"] is True and row("Set the time automatically").get_active()
    assert toasts[-1] == "Nothing changed — an administrator's password is needed to change the clock", toasts[-1]
    passed("refused: automatic time stays on, the switch goes back, and it says why")
    control("Mode", "(s)", "allow")
    toasts.clear()
    row("Set the time automatically").set_active(False)
    wait(lambda: toasts, 5)
    assert state()["NTP"] is False and toasts[-1] == "Automatic time is off", toasts
    assert any(c == "call SetNTP False True" for c in calls()), calls()
    passed("allowed: automatic time turns off in the service, asked for with a password prompt allowed")
    assert row("Date and time").get_sensitive() and sub("Set the time automatically") == "Off — the time is set by hand below"
    passed("the Set… button unlocks once the time isn't automatic")

    # ── set the date and time by hand ────────────────────────────────────
    button(row("Date and time")).emit("clicked")
    wait(lambda: window_titled("Set the date and time"), 5)
    d = window_titled("Set the date and time")
    assert d.ampm is not None and d.hour.get_adjustment().get_upper() == 12
    passed("in 12-hour mode the hour goes 1–12 with AM/PM")
    d.calendar.select_day(GLib.DateTime.new_local(2027, 3, 14, 0, 0, 0))
    d.hour.set_value(3)
    d.minute.set_value(30)
    d.ampm.set_selected(1)
    capture(d, "datetime-set")
    control("Mode", "(s)", "cancel")
    d.ok_button.emit("clicked")
    wait(lambda: d.message.get_text(), 5)
    assert d.get_visible() and d.message.get_text() == "Nothing changed — the password prompt was closed"
    assert abs(state()["offset_usec"]) < 1_000_000
    passed("a closed password prompt leaves the clock alone and the window open, saying so")
    control("Mode", "(s)", "allow")
    toasts.clear()
    d.ok_button.emit("clicked")
    wait(lambda: not d.get_visible(), 5)
    want = datetime(2027, 3, 14, 15, 30, tzinfo=detroit).timestamp()
    got = state()["now_usec"] / 1e6
    assert abs(got - want) < 30, (got, want)
    assert toasts[-1] == "The time is set to 3:30 PM", toasts
    passed("allowed: the clock is 3:30 PM on 14 March 2027 in Detroit, read back from the service")
    assert any(c.startswith("call SetTime ") and c.endswith(" False True") for c in calls())
    passed("the time goes as an absolute time, with the password prompt allowed")

    # ── time zone picker ─────────────────────────────────────────────────
    def picker():
        button(row("Time zone")).emit("clicked")
        wait(lambda: window_titled("Time zone"), 5)
        return window_titled("Time zone")
    def visible(p):
        return [html.unescape(r.get_title()) for r in walk(p.list) if isinstance(r, Adw.ActionRow) and r.get_child_visible()]
    p = picker()
    assert len(visible(p)) > 300, len(visible(p))
    current = [r for r in walk(p.list) if isinstance(r, Adw.ActionRow) and getattr(r, "zone", "") == "America/Detroit"][0]
    assert any(isinstance(w, Gtk.Image) and w.get_icon_name() == "object-select-symbolic" for w in walk(current))
    passed(f"the picker lists {len(visible(p))} zones and ticks the current one")
    for query, expect in (("germany", "Berlin"), ("new york", "New York"), ("japan", "Tokyo"), ("utc+5:30", "Kolkata")):
        p.search.set_text(query)
        settle(.25)
        assert expect in visible(p), (query, visible(p)[:10])
        passed(f"searching {query!r} finds {expect}")
    p.search.set_text("zzzz nowhere")
    settle(.25)
    assert visible(p) == []
    p.search.set_text("germany")
    settle(.25)
    capture(p, "datetime-zones")
    control("Mode", "(s)", "deny")
    toasts.clear()
    berlin = [r for r in walk(p.list) if isinstance(r, Adw.ActionRow) and getattr(r, "zone", "") == "Europe/Berlin"][0]
    berlin.emit("activated")
    wait(lambda: toasts, 5)
    assert state()["Timezone"] == "America/Detroit" and sub("Time zone") == det_label
    assert toasts[-1].startswith("Nothing changed — an administrator"), toasts
    passed("refused: the zone stays Detroit, and it says why")
    control("Mode", "(s)", "allow")
    toasts.clear()
    p = picker()
    p.search.set_text("berlin")
    settle(.25)
    [r for r in walk(p.list) if isinstance(r, Adw.ActionRow) and getattr(r, "zone", "") == "Europe/Berlin"][0].emit("activated")
    wait(lambda: toasts, 5)
    berlin_off = int(datetime.now(zoneinfo.ZoneInfo("Europe/Berlin")).utcoffset().total_seconds() // 3600)
    assert state()["Timezone"] == "Europe/Berlin" and sub("Time zone") == f"Berlin · Germany · UTC+{berlin_off}"
    assert toasts[-1] == "Time zone: Berlin"
    passed("allowed: the zone is Berlin in the service and on the row")
    settle(1.1)
    top = html.unescape(first_row().get_title())
    nb = datetime.now(zoneinfo.ZoneInfo("Europe/Berlin"))
    tb = {(nb - timedelta(seconds=s_)).strftime("%I:%M %p").lstrip("0") for s_ in (0, 61)}   # a minute may tick over
    assert top in tb, (top, tb)
    passed("the clock at the top follows the new zone")

    # ── a change made elsewhere shows up without reopening ───────────────
    control("External", "(s)", "Asia/Tokyo")
    wait(lambda: sub("Time zone").startswith("Tokyo"), 5)
    passed("a zone changed outside Settings appears on the page by itself")
    control("Mode", "(s)", "allow")
    row("Set the time automatically").set_active(True)
    wait(lambda: state()["NTP"], 5)
    control("Synced", "(b)", False)
    wait(lambda: sub("Set the time automatically") == "From the internet — waiting to get the exact time", 5)
    passed("while it hasn't reached the internet yet, it says it is waiting rather than in sync")
    control("Synced", "(b)", True)
    control("CanNTP", "(b)", False)
    wait(lambda: not row("Set the time automatically").get_sensitive(), 5)
    assert sub("Set the time automatically") == "No internet time service is installed, so set the time below"
    assert row("Date and time").get_sensitive()
    passed("with no internet time service, the switch is locked with the reason and Set… is open")
    control("CanNTP", "(b)", True)

    # ── 24-hour time: Settings, the bar and the lock screen ──────────────
    assert bar_clock()["format"] == "{:%a %b %e   %I:%M %p}"
    show()
    row("24-hour time").set_active(True)
    settle(.3)
    assert json.load(open(home / ".config/prime/settings.json"))["settings"]["clock_24h"] == "on"
    assert bar_clock()["format"] == "{:%a %b %e   %H:%M}", bar_clock()
    assert bar_clock()["format-alt"] == "{:%A, %B %d, %Y  (%I:%M %p)}"
    passed("24-hour on: the bar clock becomes 14:05 style, the other style one click away")
    assert lock_time() == "$TIME", lock_time()
    passed("24-hour on: the lock screen's clock uses hyprlock's 24-hour time")
    settle(1.1)
    top = html.unescape(first_row().get_title())
    assert "M" not in top and len(top) == 5 and top[2] == ":", top
    passed(f"24-hour on: the clock at the top reads {top}")
    row("Set the time automatically").set_active(False)
    wait(lambda: not state()["NTP"], 5)
    button(row("Date and time")).emit("clicked")
    wait(lambda: window_titled("Set the date and time"), 5)
    d = window_titled("Set the date and time")
    assert d.ampm is None and d.hour.get_adjustment().get_upper() == 23 and d.hour.get_adjustment().get_lower() == 0
    d.close()
    passed("in 24-hour mode the hour goes 0–23 with no AM/PM")
    capture(win, "datetime-24h")
    # someone's own bar config keeps its own format
    (home / ".config/waybar").mkdir(parents=True, exist_ok=True)
    (home / ".config/waybar/config.jsonc").write_text('{"modules-right": ["clock"], "clock": {"format": "{:%H.%M}"}}')
    assert bar_clock()["format"] == "{:%H.%M}"
    (home / ".config/waybar/config.jsonc").unlink()
    passed("a clock format someone wrote themselves is left exactly as written")
    show()
    row("24-hour time").set_active(False)
    settle(.3)
    assert bar_clock()["format"] == "{:%a %b %e   %I:%M %p}" and lock_time() == LOCK_12H
    passed("24-hour off: the bar and the lock screen go back to 2:05 PM style")
    row("24-hour time").set_active(True)
    settle(.3)
    r = subprocess.run(["layer/bin/prime-settings", "run", "reset_settings", '{"section": "datetime"}'],
                       capture_output=True, text=True)
    assert json.loads(r.stdout)["ok"], r.stdout
    assert "clock_24h" not in json.load(open(home / ".config/prime/settings.json"))["settings"]
    assert bar_clock()["format"] == "{:%a %b %e   %I:%M %p}" and lock_time() == LOCK_12H
    passed("resetting Date & Time puts the 12-hour clock back on the bar and lock screen")

    # ── a refused change asks once and shows what is really set ──────────
    # (shared switch and menu helpers: putting a refused switch back used to
    # re-fire it, so Settings asked the toolbox again and again, forever)
    hypr = home / ".config/hypr/hyprland.conf"
    hypr.rename(hypr.with_suffix(".away"))
    audit_log = home / ".config/prime/audit.jsonl"
    before = len(audit_log.read_text().splitlines()) if audit_log.exists() else 0
    show()
    toasts.clear()
    row("24-hour time").set_active(True)
    settle(1.5)
    after = len(audit_log.read_text().splitlines()) if audit_log.exists() else 0
    assert not row("24-hour time").get_active(), "the refused switch stayed on"
    assert len(toasts) == 1 and "missing" in toasts[0], toasts
    assert after - before <= 1, f"the toolbox was asked {after - before} times"
    passed("a refused switch asks once, goes back off, and says why")
    win.show("accessibility")             # a menu row that goes through the same toolbox
    settle(.2)
    size = rows()["Pointer size"][0]
    was = size.get_selected()
    toasts.clear()
    size.set_selected(1 - was)
    settle(1.5)
    assert size.get_selected() == was and len(toasts) == 1, (size.get_selected(), toasts)
    passed("a refused menu choice asks once and goes back to what is really set")
    hypr.with_suffix(".away").rename(hypr)

    # ── search ───────────────────────────────────────────────────────────
    for query, title in (("timezone", "Time zone"), ("24 hour", "24-hour time"), ("wrong time", "Date and time"),
                         ("internet time", "Set the time automatically")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, \
            f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()

    # ── the service isn't there ──────────────────────────────────────────
    fake.terminate()
    fake.wait()
    show()
    r = rows()
    assert "The clock service isn't running" in r and "Time zone" not in r and "Date and time" not in r
    passed("with the clock service gone, the page says so and offers no dead buttons")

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
try:
    with patch.object(Adw.Application, "run", launch):
        assert settings["gui"]() == 0
finally:
    if fake.poll() is None:
        fake.terminate()
assert not errors
print(f"\n{count} passed\nALL PASSED")
PY

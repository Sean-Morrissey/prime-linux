#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Top Bar in Settings, used for real in Xvfb, every effect read back from the bar
# config prime-bar builds (what waybar is given): the clock's weekday, date,
# seconds and 24-hour time, and each item hidden or shown in its place, also in
# the keyboard list (Super+Alt+B). The essential items can't be hidden; a clock
# format someone wrote themselves is left alone; settings survive a rebuild and
# reset puts them back. When the bar isn't running the page says so and starts
# it. Nothing on this desktop changes (HOME is temporary, no Hyprland or bar is
# touched). Real waybar on Hyprland: tests/vm/bar/.
#   bash tests/check-settings-bar.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'fusermount3 -uz "$tmp/run/doc" 2>/dev/null || fusermount -uz "$tmp/run/doc" 2>/dev/null || true; rm -rf "$tmp" 2>/dev/null || { sleep 1; rm -rf "$tmp" 2>/dev/null; } || true' EXIT   # the document portal's mount can outlive the session
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub notify-send ':'
stub swaync-client ':'
stub pgrep 'case " $* " in *" -x waybar "*) [ -f "$HOME/bar-running" ] ;; *) exit 1 ;; esac'
stub pkill 'echo "pkill $*" >> "$HOME/leak.log"'
stub hyprctl 'case "$*" in
  version*) echo "{\"tag\":\"v0.56.0\"}" ;;            # a read: which workspaces module works
  *) echo "hyprctl $*" >> "$HOME/leak.log" ;;              # anything else would be a change
esac'
stub systemctl 'echo "systemctl $*" >> "$HOME/leak.log"'
touch "$tmp/bar-running"

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 TZ=UTC \
    timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1400x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, json, os, re, runpy, subprocess, sys, time, traceback
faulthandler.dump_traceback_later(220, exit=True)
from datetime import datetime
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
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

def state():
    p = home / ".config/prime/settings.json"
    return json.loads(p.read_text()).get("settings", {}) if p.exists() else {}

def bar():
    """The top bar exactly as waybar is given it."""
    return json.loads(subprocess.run(["prime-bar", "--print", "top"], capture_output=True, text=True,
                                     check=True).stdout)

def placed(cfg):
    out = []
    for side in ("modules-left", "modules-center", "modules-right"):
        for m in cfg.get(side, []):
            out += [f"{m}[" + ",".join(cfg[m]["modules"]) + "]"] if m.startswith("group/") else [m]
    return out

def flat(cfg):
    return [m for x in placed(cfg) for m in re.split(r"[\[\],]", x) if m]

def keys_list():
    r = subprocess.run(["prime-bar", "--keys", "--list"], capture_output=True, text=True, check=True)
    return [l.split("\t")[0] for l in r.stdout.splitlines()]

launched = []
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeBarUI")
settings["gui"].__globals__["launch"] = lambda *a: launched.append(list(a))
LAPTOP = any(n.startswith("BAT") for n in os.listdir("/sys/class/power_supply")) \
    if os.path.isdir("/sys/class/power_supply") else False

def audit(win):
    win.set_default_size(1080, 1300)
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
    def row(title, root=None):
        return rows(root)[title][0]
    def sub(title, root=None):
        return html.unescape(row(title, root).get_subtitle() or "")
    def button(r, label):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label() == label)
    def groups(root=None):
        return {html.unescape(w.get_title()): w for w in walk(root or page())
                if isinstance(w, Adw.PreferencesGroup) and w.get_title()}
    def show():
        win.show("bar")
        settle(.3)
    def preview():
        return html.unescape(groups()["Clock"].get_first_child() and
                             next(w for w in walk(groups()["Clock"]) if isinstance(w, Adw.ActionRow)).get_title())
    def flip(title, on):
        row(title).set_active(on)
        settle(.3)

    # ── where it is ──────────────────────────────────────────────────────
    side = [p for p, *_ in settings["PAGES"]]
    groups_ = dict(settings["SIDEBAR_GROUPS"])
    assert "bar" in side and groups_["Personalization"].index("bar") == groups_["Personalization"].index("dock") + 1
    show()
    assert win.content_view.get_title() == "Top Bar" if hasattr(win.content_view, "get_title") else True
    assert list(groups())[:3] == ["Clock", "Items", "If the bar goes missing"], list(groups())
    assert "Your own clock format" not in rows()
    passed("Top Bar has its own page, in Personalization after Dock: Clock, Items, If the bar goes missing")

    # ── defaults: what the page says is what the bar has ─────────────────
    cfg = bar()
    shipped = "{:%a %b %e   %I:%M %p}"
    assert cfg["clock"]["format"] == shipped, cfg["clock"]
    want = re.sub(r"\s+", " ", datetime.now().strftime(shipped[2:-1])).strip()
    p = preview()
    assert p in (want, re.sub(r"\s+", " ", datetime.now().strftime(shipped[2:-1])).strip()), (p, want)
    states = {t: row(t).get_active() for t in ("Show the weekday", "Show the date", "Show seconds", "24-hour time")}
    assert states == {"Show the weekday": True, "Show the date": True, "Show seconds": False, "24-hour time": False}, states
    passed(f"clock as shipped: weekday and date on, seconds and 24-hour off; the preview reads {p!r}, as the bar does")

    items = [t for t, rs in rows(groups()["Items"]).items() if isinstance(rs[0], Adw.SwitchRow)]
    expect = ["Workspaces", "Now playing", "Keyboard layout", "App icons", "Network", "Bluetooth", "Sound"] \
        + (["Battery"] if LAPTOP else []) + ["Processor, memory and graphics use", "Updates"]
    assert items == expect, items
    on = {t: row(t).get_active() for t in items}
    assert all(on[t] for t in items if t != "Processor, memory and graphics use") \
        and not on["Processor, memory and graphics use"], on
    passed("items in bar order, left to right; all shown but the usage meters, as on the bar"
           + ("" if LAPTOP else " (no Battery switch: no battery here)"))
    always = sub("Always on the bar")
    assert always.startswith("Start, Clock, Screen recording, Quick Settings, Notifications and Power"), always
    passed("Start, Clock, Screen recording, Quick Settings, Notifications and Power are named as always there")
    capture(win, "bar-page")
    sw = next(w for w in walk(page()) if isinstance(w, Gtk.ScrolledWindow))
    adj = sw.get_vadjustment(); settle(.3); adj.set_value(adj.get_upper()); settle(.3)
    capture(win, "bar-page-end")
    adj.set_value(0)

    # ── clock ────────────────────────────────────────────────────────────
    flip("Show seconds", True)
    assert state().get("clock_seconds") == "on" and bar()["clock"]["format"] == "{:%a %b %e   %I:%M:%S %p}"
    assert re.search(r"\d\d:\d\d:\d\d [AP]M$", preview()), preview()
    first = preview()
    wait(lambda: preview() != first, 4)          # a busy machine can be late by a tick; it must still move
    passed(f"seconds: saved, the bar's format gains :%S, and the preview ticks ({first!r} → {preview()!r})")
    flip("Show the weekday", False)
    assert bar()["clock"]["format"] == "{:%b %e   %I:%M:%S %p}" and not preview()[:3].isalpha() or \
        preview()[:3] == datetime.now().strftime("%b")
    flip("Show the date", False)
    assert bar()["clock"]["format"] == "{:%I:%M:%S %p}", bar()["clock"]
    assert re.fullmatch(r"\d\d:\d\d:\d\d [AP]M", preview()), preview()
    passed("weekday off, then date off: the bar shows the time alone (" + preview() + ")")
    flip("24-hour time", True)
    c = bar()["clock"]
    assert c["format"] == "{:%H:%M:%S}" and c["format-alt"] == "{:%A, %B %d, %Y  (%I:%M %p)}", c
    assert re.fullmatch(r"\d\d:\d\d:\d\d", preview()) and state().get("clock_24h") == "on", preview()
    assert sub("Show seconds") == "14:05:09", sub("Show seconds")      # the example follows the switch
    passed("24-hour: %H, no AM/PM, the seconds example too; one click on the clock still shows the long date with 12-hour time")
    flip("Show the date", True); flip("Show the weekday", True)
    assert bar()["clock"]["format"] == "{:%a %b %e   %H:%M:%S}"
    passed("weekday and date back: '%a %b %e   %H:%M:%S'")

    # ── items ────────────────────────────────────────────────────────────
    flip("App icons", False)
    cfg = bar()
    assert "tray" not in flat(cfg) and "bar.tray" not in keys_list()
    assert state()["bar_items"] == {"tray": False}
    passed("App icons off: tray gone from the bar and from the keyboard list (Super+Alt+B)")
    before = placed(cfg)
    for t in ("Network", "Bluetooth", "Sound") + (("Battery",) if LAPTOP else ()):
        flip(t, False)
    cfg = bar()
    if not LAPTOP:
        assert "battery" in cfg["group/status"]["modules"], cfg["group/status"]
        flip_ok, _m = settings["toolbox"]("set_bar_item", {"item": "battery", "shown": "off"})
        assert flip_ok
        cfg = bar()
    assert "group/status" not in placed(cfg) and not {"network", "bluetooth", "custom/audio"} & set(flat(cfg)), placed(cfg)
    passed("network, Bluetooth, sound and battery off: their whole group leaves the bar (no empty frame)")
    flip("Processor, memory and graphics use", True)
    cfg = bar()
    r = cfg["modules-right"]
    assert r.index("group/stats") == r.index("custom/updates") - 1 and r[r.index("group/stats") - 1] == "custom/keyboard", r
    assert {"bar.cpu", "bar.memory", "bar.gpu"} <= set(keys_list())
    passed("usage meters on: placed where the status icons were, and in the keyboard list: " + " ".join(r))
    for t in ("Network", "Bluetooth", "Sound"):
        flip(t, True)
    settings["toolbox"]("set_bar_item", {"item": "battery", "shown": "on"})
    cfg = bar()
    r = cfg["modules-right"]
    assert cfg["group/status"]["modules"] == ["network", "bluetooth", "custom/audio", "battery"], cfg["group/status"]
    assert r.index("group/status") < r.index("group/stats"), r
    passed("status icons back, in their own order, before the meters")
    flip("Workspaces", False); flip("Now playing", False); flip("Updates", False); flip("Keyboard layout", False)
    cfg = bar()
    assert cfg["modules-left"] == ["image#logo"] and cfg["modules-center"] == ["clock"], cfg["modules-left"]
    assert cfg["modules-right"] == ["custom/recording", "custom/toggles", "group/status", "group/stats",
                                    "custom/notification", "custom/power"], cfg["modules-right"]
    passed("with everything off that can be: Start · clock · recording, Quick Settings, status, meters, "
           "notifications, power — the bar stays reachable")
    capture(win, "bar-page-changed")

    # ── what can't be hidden ─────────────────────────────────────────────
    before = state()
    for item in ("logo", "clock", "toggles", "notification", "power", "recording"):
        ok_, msg = settings["toolbox"]("set_bar_item", {"item": item, "shown": "off"})
        assert not ok_ and "always stays" in msg, (item, msg)
    ok_, msg = settings["toolbox"]("set_bar_item", {"item": "nonsense", "shown": "off"})
    assert not ok_
    assert state() == before and "custom/power" in flat(bar())
    passed("Start, clock, Quick Settings, recording, notifications and power refuse to hide; unknown items too")

    # ── persistence ──────────────────────────────────────────────────────
    show()
    got = {t: row(t).get_active() for t in ("Show seconds", "24-hour time", "Workspaces", "App icons",
                                            "Processor, memory and graphics use", "Network")}
    assert got == {"Show seconds": True, "24-hour time": True, "Workspaces": False, "App icons": False,
                   "Processor, memory and graphics use": True, "Network": True}, got
    env = dict(os.environ)
    fresh = subprocess.run([sys.executable, "-c", "import json,sys; print(json.load(open(sys.argv[1]))"
                            "['settings']['bar_items'])", str(home / ".config/prime/settings.json")],
                           capture_output=True, text=True, env=env).stdout
    assert "'tray': False" in fresh and "'stats': True" in fresh, fresh
    passed("settings kept: the page rebuilt reads every choice back, and they're saved for the next sign-in")

    # ── reset ────────────────────────────────────────────────────────────
    rr = row("Reset to defaults")
    assert "24-hour time stays" in sub("Reset to defaults")
    button(rr, "Reset to defaults").emit("clicked")
    settle(.3)
    dlg = next(w for w in walk(win) if type(w).__name__ == "AlertDialog")
    dlg.emit("response", "reset")
    dlg.close()
    wait(lambda: "bar_items" not in state() and "clock_seconds" not in state(), 10)
    settle(.5)
    s = state()
    assert not {"bar_items", "clock_seconds", "clock_weekday", "clock_date"} & set(s) and s.get("clock_24h") == "on", s
    cfg = bar()
    assert cfg["clock"]["format"] == "{:%a %b %e   %H:%M}" and "tray" in flat(cfg) and "group/stats" not in flat(cfg)
    show()
    assert row("App icons").get_active() and not row("Show seconds").get_active() and row("24-hour time").get_active()
    passed("Reset: every item and the clock back as shipped; 24-hour time stays (it's Date & Time's, as the row says)")
    settings["toolbox"]("change_setting", {"setting": "clock_24h", "value": "off"})
    assert bar()["clock"]["format"] == "{:%a %b %e   %I:%M %p}"

    # ── a clock someone wrote themselves ─────────────────────────────────
    user = home / ".config/waybar/config.jsonc"
    user.parent.mkdir(parents=True)
    base = json.loads(json.dumps(bar()))
    base["clock"]["format"] = "{:%H.%M}"
    user.write_text("// mine\n" + json.dumps(base))
    show()
    assert "Your own clock format" in rows() and re.fullmatch(r"\d\d\.\d\d", preview()), preview()
    flip("Show seconds", True)
    assert bar()["clock"]["format"] == "{:%H.%M}" and state().get("clock_seconds") == "on"
    flip("App icons", False)
    assert "tray" not in flat(bar())
    passed("a clock format of your own (~/.config/waybar) is left exactly as written; items still follow the page")
    user.unlink()
    settings["toolbox"]("reset_settings", {"section": "bar"})

    # ── keep the bar reachable ───────────────────────────────────────────
    show()
    assert "The top bar isn't running" not in rows()
    launched.clear()
    button(row("Restart the bar"), "Restart").emit("clicked")
    button(row("Use the bar from the keyboard"), "Open").emit("clicked")
    assert launched == [["prime-bar", "restart"], ["prime-bar", "--keys"]], launched
    assert "Super+W" in sub("Restart the bar") and "Super+Alt+B" in sub("Use the bar from the keyboard")
    passed("Restart the bar (Super+W) and the bar from the keyboard (Super+Alt+B) are on the page and run")
    (home / "bar-running").unlink()
    show()
    warn = row("The top bar isn't running")
    launched.clear()
    button(warn, "Start the bar").emit("clicked")
    assert launched == [["prime-bar", "restart"]] and any("Starting the top bar" in t for t in toasts), launched
    passed("bar not running: the page says so first thing, and Start the bar starts it")
    capture(win, "bar-page-not-running")
    (home / "bar-running").touch()

    # ── search ───────────────────────────────────────────────────────────
    for query, title in (("seconds", "Show seconds"), ("system tray", "App icons"), ("cpu", "Processor, memory and graphics use"),
                         ("bar missing", "Restart the bar"), ("day of the week", "Show the weekday")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()
    assert not (home / "leak.log").exists(), (home / "leak.log").read_text()
    passed("the bar, Hyprland and systemd on this machine were never asked to change anything")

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

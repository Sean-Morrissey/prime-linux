#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Mouse & Touchpad in Settings, used for real in Xvfb, every effect read back from
# the Prime block in hyprland.conf (what Hyprland reads): pointer speed,
# acceleration, left-handed buttons, the mouse wheel's and the touchpad's
# scrolling direction (each its own setting; an older single setting still steers
# the wheel until it has its own), tap to click and the touchpad while typing.
# The tap-to-click guard replaces the switch with an explanation; the gestures are
# described as configured; reset and search. Nothing on this desktop changes.
# Real Hyprland: tests/vm/pages/hyprland.sh.
#   bash tests/check-settings-mouse.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'fusermount3 -uz "$tmp/run/doc" 2>/dev/null || fusermount -uz "$tmp/run/doc" 2>/dev/null || true; rm -rf "$tmp" 2>/dev/null || { sleep 1; rm -rf "$tmp" 2>/dev/null; } || true' EXIT   # the document portal's mount can outlive the session
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub notify-send ':'
stub swaync-client ':'
stub pkill 'echo "pkill $*" >> "$HOME/leak.log"'
stub hyprctl 'case "$*" in
  version*) echo "{\"tag\":\"v0.56.0\"}" ;;            # a read: which workspaces module works
  *) echo "hyprctl $*" >> "$HOME/leak.log" ;;              # anything else would be a change
esac'
stub systemctl 'echo "systemctl $*" >> "$HOME/leak.log"'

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

launched = []
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeMouseUI")
settings["gui"].__globals__["launch"] = lambda *a: launched.append(list(a))

def audit(win):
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
    def row(title, root=None):
        return rows(root)[title][0]
    def sub(title, root=None):
        return html.unescape(row(title, root).get_subtitle() or "")
    def groups(root=None):
        return {html.unescape(w.get_title()): w for w in walk(root or page())
                if isinstance(w, Adw.PreferencesGroup) and w.get_title()}
    def show():
        win.show("mouse")
        settle(.3)
    def flip(title, on):
        row(title).set_active(on)
        settle(.3)
    def block():
        t = (home / ".config/hypr/hyprland.conf").read_text()
        m = re.search(r">>> Prime settings >>>(.*?)<<< Prime settings", t, re.S)
        lines = (m.group(1) if m else "").splitlines()
        out, where = {}, []
        for l in lines:
            l = l.strip()
            if l.endswith("{"):
                where.append(l[:-1].strip())
            elif l == "}":
                where.pop()
            elif "=" in l and not l.startswith("#") and where[:1] == ["input"]:
                k, v = (x.strip() for x in l.split("=", 1))
                out[":".join(where[1:] + [k])] = v
        return out

    show()
    assert list(groups())[:3] == ["Mouse", "Touchpad", "Gestures"], list(groups())
    want = ["Pointer speed", "Acceleration", "Left-handed", "Natural scrolling"]
    assert [t for t in rows(groups()["Mouse"])] == want, list(rows(groups()["Mouse"]))
    assert [t for t in rows(groups()["Touchpad"])] == ["Tap to click", "Natural touchpad scrolling",
                                                        "Touchpad works while typing"], list(rows(groups()["Touchpad"]))
    # what the page says before anything is set is what Prime ships (layer/default/hypr/input.conf)
    shipped = (Path("layer/default/hypr/input.conf")).read_text()
    assert "accel_profile = flat" in shipped and not row("Acceleration").get_active()
    assert not row("Left-handed").get_active() and not row("Natural scrolling").get_active()
    assert "natural_scroll = true" in shipped.split("touchpad {")[1] and row("Natural touchpad scrolling").get_active()
    assert "tap-to-click = true" in shipped and row("Tap to click").get_active()
    assert "disable_while_typing = true" in shipped and not row("Touchpad works while typing").get_active()
    passed("Mouse, Touchpad, Gestures; every switch starts where the shipped config is "
           "(no acceleration, usual wheel, natural touchpad, tap on, touchpad pauses while typing)")
    capture(win, "mouse-page")

    flip("Acceleration", True)
    assert block().get("accel_profile") == "adaptive" and state()["mouse_acceleration"] == "on"
    flip("Acceleration", False)
    assert block().get("accel_profile") == "flat"
    passed("Acceleration on → accel_profile adaptive, off → flat")
    flip("Left-handed", True)
    assert block().get("left_handed") == "true"
    flip("Left-handed", False)
    assert block().get("left_handed") == "false"
    passed("Left-handed on → left_handed true, off → false")
    s = row("Pointer speed")
    adj = next(w for w in walk(s) if isinstance(w, Gtk.Scale)).get_adjustment()
    adj.set_value(0.5); settle(.8)
    assert block().get("sensitivity") == "0.50", block()
    adj.set_value(0); settle(.8)
    assert block().get("sensitivity") == "0.00"
    passed("Pointer speed +0.50 → sensitivity 0.50, and back to 0")

    flip("Natural scrolling", True)
    b = block()
    assert b.get("natural_scroll") == "true" and "touchpad:natural_scroll" not in b, b
    passed("Natural scrolling (the wheel) on → input natural_scroll true; the touchpad's is left alone")
    flip("Natural touchpad scrolling", False)
    b = block()
    assert b.get("touchpad:natural_scroll") == "false" and b.get("natural_scroll") == "true", b
    passed("Natural touchpad scrolling off → touchpad natural_scroll false; the wheel keeps its own")
    flip("Natural scrolling", False); flip("Natural touchpad scrolling", True)
    b = block()
    assert b.get("natural_scroll") == "false" and b.get("touchpad:natural_scroll") == "true", b

    # someone who set the one old switch: the wheel follows it until it has its own
    st = json.loads((home / ".config/prime/settings.json").read_text())
    st["settings"].pop("mouse_natural_scroll", None); st["settings"]["natural_scroll"] = "on"
    (home / ".config/prime/settings.json").write_text(json.dumps(st))
    settings["toolbox"]("change_setting", {"setting": "animations", "value": "on"})    # any save rewrites the block
    b = block()
    assert b.get("natural_scroll") == "true" and b.get("touchpad:natural_scroll") == "true", b
    show()
    assert row("Natural scrolling").get_active() and row("Natural touchpad scrolling").get_active()
    flip("Natural touchpad scrolling", False)
    b = block()
    assert b.get("natural_scroll") == "true" and b.get("touchpad:natural_scroll") == "false", b
    assert state()["mouse_natural_scroll"] == "on"
    passed("an older setting (one switch for both) still steers the wheel, which keeps its direction "
           "when the touchpad's is changed")

    flip("Tap to click", False)
    assert block().get("touchpad:tap-to-click") == "false"
    flip("Tap to click", True)
    assert block().get("touchpad:tap-to-click") == "true"
    passed("Tap to click off → tap-to-click false, on → true")
    flip("Touchpad works while typing", True)
    assert block().get("touchpad:disable_while_typing") == "false"
    flip("Touchpad works while typing", False)
    assert block().get("touchpad:disable_while_typing") == "true"
    passed("Touchpad works while typing on → disable_while_typing false, off → true")

    g = groups()["Gestures"]
    three, four = sub("Swipe with three fingers", g), sub("Swipe with four fingers", g)
    for line, words in (("gesture = 3, horizontal, workspace", ("Left or right", "workspace")),
                        ("gesture = 3, vertical, dispatcher, togglespecialworkspace, minimized", ("Up or down", "minimised")),
                        ("gesture = 4, horizontal, move", ("moves the window",)),
                        ("gesture = 4, vertical, fullscreen", ("full screen",))):
        assert line in shipped, line
        assert all(w in (three if line.startswith("gesture = 3") else four) for w in words), (line, three, four)
    passed("the gesture rows say exactly what the four configured gestures do")

    # the tap guard: the switch makes way for an explanation
    real_sh = settings["gui"].__globals__["sh"]
    settings["gui"].__globals__["sh"] = lambda *a, **k: "blocked" if a[:2] == ("prime-settings", "--tap-guard") else real_sh(*a, **k)
    show()
    assert "Tap to click" not in rows() and "Tap to click is off" in rows()
    settings["gui"].__globals__["sh"] = real_sh
    passed("on the guarded touchpad driver the page explains instead of offering the switch")

    show()
    flip("Acceleration", True); flip("Left-handed", True); flip("Natural scrolling", True)
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "mouse"})
    assert ok_, msg
    b = block()
    assert not b, b
    show()
    assert not row("Acceleration").get_active() and not row("Left-handed").get_active() \
        and not row("Natural scrolling").get_active() and row("Natural touchpad scrolling").get_active()
    passed("Reset: the block has no input lines left (the shipped config applies) and the page reads it so")

    for query, title in (("swap buttons", "Left-handed"), ("palm rejection", "Touchpad works while typing"),
                         ("scroll direction", "Natural scrolling"), ("gestures", "Swipe with three fingers"),
                         ("pointer precision", "Acceleration")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()
    assert not (home / "leak.log").exists(), (home / "leak.log").read_text()
    passed("Hyprland on this machine was never asked to change anything")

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

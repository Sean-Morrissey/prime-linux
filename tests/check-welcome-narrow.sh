#!/usr/bin/env bash
# Welcome when it doesn't get the whole screen: tiled beside another window on a
# 1280x800 screen (about 630 px wide), smaller still, and with the display scaled
# 2x. On every step, with normal and larger text, the window really is that size
# (nothing in it needs more), and Back / Skip / Continue lie wholly inside it.
# Then the keyboard, with real key presses: Tab reaches every control on the step
# and the Continue button, with the focus ring showing; Enter in the name field
# continues; Escape goes back one step (a popover open: closes just that), does
# nothing on the first and last steps, and never closes Welcome or marks the setup
# skipped. Runs in Xvfb with a throwaway
# HOME; nothing is applied (the settings calls are stand-ins).
#
#   tests/check-welcome-narrow.sh            PRIME_WELCOME=path  checks another copy
set -u
cd "$(dirname "$0")/.." || exit 1
W="${PRIME_WELCOME:-layer/bin/prime-welcome}"
for tool in xvfb-run xdotool; do command -v $tool >/dev/null || { echo "needs $tool"; exit 1; }; done
python3 -c "import gi; gi.require_version('Gtk','4.0'); gi.require_version('Adw','1')" 2>/dev/null \
    || { echo "needs GTK 4 + libadwaita for Python"; exit 1; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -m700 "$T/run"
cat > "$T/check.py" <<'PY'
import os, runpy, shutil, subprocess, sys, time, traceback
from pathlib import Path
import faulthandler; faulthandler.dump_traceback_later(70, exit=True)   # a hang says where it is
from unittest.mock import Mock, patch
import gi
gi.require_version("Gtk", "4.0"); gi.require_version("Adw", "1"); gi.require_version("GdkX11", "4.0")
from gi.repository import Adw, Gio, GLib, Gtk, GdkX11

path, scale, shots = sys.argv[1], int(os.environ.get("GDK_SCALE", "1")), os.environ.get("SHOTS")
# logical sizes: the default, 1280x800 halved (with a gap or a bar taken off), smaller, the smallest
# Welcome asks for;
# at 2x the same 1280x800 screen is 640x400 (less a bar and gaps), so half of it is about 315x380.
# Xvfb reports a 1280x1024 monitor whatever its screen size, and GTK keeps windows within it.
SIZES = {1: [(820, 680), (640, 800), (630, 760), (480, 600), (300, 360)], 2: [(630, 390), (315, 380)]}[scale]
KEYS = {1: [(630, 760), (480, 600)], 2: [(315, 380)]}[scale]
fails, passes = [], [0]


def check(what, cond, detail=""):
    if cond:
        passes[0] += 1
    else:
        fails.append(f"{what} {detail}".strip())
        print(f"  FAIL  {what} {detail}")


def settle(t=.25):
    ctx, end = GLib.MainContext.default(), time.time() + t
    while time.time() < end:
        while ctx.pending():
            ctx.iteration(False)
        time.sleep(.01)


def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()


def inside(w, win):
    ok, b = w.compute_bounds(win)
    return ok and b.get_x() >= 0 and b.get_y() >= 0 and b.get_x() + b.get_width() <= win.get_width() + .5 \
        and b.get_y() + b.get_height() <= win.get_height() + .5, \
        (round(b.get_x()), round(b.get_y()), round(b.get_width()), round(b.get_height())) if ok else None


def shown(w):
    return w.get_mapped() and w.get_child_visible()


def show(win, name):
    win.stack.set_visible_child_name(name)
    if name == "done" and not win.finished:
        win.fill_done([("Accent colour", "Sapphire", True), ("Updates", "Automatic (recommended)", True),
                       ("Gaming pack", "Installing…", "installing", "In its own window — it asks for your password once"),
                       ("Coding pack", "Couldn't switch it on. Try again in Settings › Apps", False)])
    win.update_nav()
    settle()


def controls(page):
    """What the keyboard has to reach on a step: every entry, switch and tick, one swatch and one wallpaper."""
    out = [w for w in walk(page) if isinstance(w, (Gtk.Text, Gtk.Switch, Gtk.CheckButton)) and shown(w)
           and w.get_focusable() and w.is_sensitive() and not w.has_css_class("mock-switch")]
    for flow in (w for w in walk(page) if isinstance(w, Gtk.FlowBox)):
        kids = [w for w in walk(flow) if isinstance(w, Gtk.ToggleButton)]
        out += kids[:1]
    return out


def press(win, key):
    subprocess.run(["xdotool", "key", "--clearmodifiers", key], check=True)
    settle(.1)                          # and scrolled to it
    return win.get_focus()


def exercise(app, argv):
    app.set_flags(Gio.ApplicationFlags.NON_UNIQUE)
    app.register(None)
    app.activate()
    win = app.get_active_window()
    win.stack.set_transition_type(Gtk.StackTransitionType.NONE)
    win.poll_installs = lambda: False       # the summary's "installing" row stays put while it's checked
    settle(1)
    xid = GdkX11.X11Surface.get_xid(win.get_surface())
    # without a window manager GTK draws its own resize border, outside the window's content
    surface = win.get_surface()
    dx, dy = surface.get_width() - win.get_width(), surface.get_height() - win.get_height()
    size = lambda w, h: (win.set_default_size(w + dx, h + dy), settle(.6))
    for large in (False, True):
        win.large.set_active(large)
        for w, h in SIZES:
            size(w, h)
            tag = f"{w}x{h}@{scale}x{' large text' if large else ''}"
            for name in win.pages:
                show(win, name)
                where = f"{tag} {name}:"
                cw = win.get_content().measure(Gtk.Orientation.HORIZONTAL, -1)[0]
                ch = win.get_content().measure(Gtk.Orientation.VERTICAL, w)[0]
                check(f"{where} the step fits the window", cw <= w and ch <= h, f"(needs {cw}x{ch})")
                check(f"{where} the window is the size it was given", (win.get_width(), win.get_height()) == (w, h),
                      f"(is {win.get_width()}x{win.get_height()})")
                for b in (win.back, win.skip, win.next):
                    if not b.get_visible():
                        continue
                    ok, box = inside(b, win)
                    label = b.get_label().replace("_", "")
                    check(f"{where} {label} is wholly inside the window", ok and shown(b), f"(at {box}, window {win.get_width()}x{win.get_height()})")
                    need_w = b.measure(Gtk.Orientation.HORIZONTAL, -1)[0]
                    check(f"{where} {label} has its full width", box and box[2] >= need_w, f"({box and box[2]} of {need_w})")
                check(f"{where} Continue can take the keyboard focus", win.next.get_focusable() and win.next.get_can_focus()
                      and win.next.is_sensitive())
                if shots and shutil.which("import") and not large:
                    subprocess.run(["import", "-window", "root", "-crop", f"{(w + dx) * scale}x{(h + dy) * scale}+0+0",
                                    os.path.join(shots, f"{w}x{h}-{scale}x-{win.pages.index(name) + 1:02d}-{name}.png")])
    win.large.set_active(False)
    # the keyboard, with real key presses
    subprocess.run(["xdotool", "windowfocus", "--sync", str(xid)], check=True)
    for w, h in KEYS:
        size(w, h)
        for name in win.pages:
            show(win, name)
            where = f"{w}x{h}@{scale}x {name}:"
            page = win.stack.get_child_by_name(name)
            need = controls(page) + [b for b in (win.back, win.skip, win.next) if b.get_visible()]
            win.set_focus(None)
            settle(.1)
            seen, ring, hidden = [], True, []
            got = lambda c: any(s is c or s.is_ancestor(c) or c.is_ancestor(s) for s in seen)
            for _ in range(40):
                f = press(win, "Tab")
                if f is None:
                    continue
                seen.append(f)
                ring &= win.get_focus_visible()
                for _wait in range(8):              # scrolling to it is animated
                    ok, _box = inside(f, win)
                    if ok:
                        break
                    settle(.08)
                if not ok:
                    hidden.append(type(f).__name__)
                if all(got(c) for c in need):
                    break
            missing = [f"{type(c).__name__}:{c.get_tooltip_text() or (c.get_label() if hasattr(c, 'get_label') else '')}"
                       for c in need if not got(c)]
            check(f"{where} Tab reaches every control and Continue", not missing, f"(missing {missing})")
            check(f"{where} the focus ring shows", ring and seen)
            check(f"{where} each focused control is scrolled into view", not hidden, f"({hidden})")
    marker = Path(g["MARKER"])
    untouched = lambda: win.get_visible() and win in app.get_windows() and not marker.exists()
    show(win, "welcome")
    win.name_row.set_text("Sam")
    win.name_row.grab_focus()
    settle(.2)
    press(win, "Escape")
    settle(.3)
    check("Escape on the first step does nothing: same step, still open, setup not marked skipped",
          win.stack.get_visible_child_name() == "welcome" and untouched())
    press(win, "Return")
    settle(.5)                              # a button pressed by Enter clicks a moment later
    check("Enter in the name field continues", win.stack.get_visible_child_name() == win.pages[1],
          win.stack.get_visible_child_name())
    # choices on the way, then Escape all the way back: one step each, nothing lost or closed
    swatch = next(w for w in walk(win.stack.get_child_by_name("look"))
                  if isinstance(w, Gtk.ToggleButton) and w.has_css_class("swatch-34d399"))
    swatch.set_active(True)
    win.go(1)
    win.use_checks["coding"].set_active(True)
    win.go(1)
    win.upd["ask"].set_active(True)
    while win.stack.get_visible_child_name() != "autonomy":
        win.go(1)
    win.auto_rows["suggest"].set_active(True)
    settle(.2)
    # a popover is open: Escape closes it first and doesn't go back as well
    pop = Gtk.Popover(child=Gtk.Label(label="a popover"))
    pop.set_parent(win.next)
    pop.popup()
    settle(.4)
    was_open = pop.get_visible()
    press(win, "Escape")
    settle(.4)
    check("with a popover open, Escape closes only the popover", was_open and not pop.get_visible()
          and win.stack.get_visible_child_name() == "autonomy" and untouched(),
          f"(popover was open {was_open}, now {pop.get_visible()}, step {win.stack.get_visible_child_name()})")
    pop.unparent()
    steps = []
    for _ in range(len(win.pages) + 1):
        before = win.pages.index(win.stack.get_visible_child_name())
        press(win, "Escape")
        settle(.2)
        steps.append((before, win.pages.index(win.stack.get_visible_child_name()), untouched()))
    check("Escape goes back one step at a time to the first and never closes or marks setup skipped",
          all(b - a == (1 if b else 0) and ok for b, a, ok in steps) and steps[-1][1] == 0, steps)
    check("going back with Escape keeps every choice", win.name_row.get_text() == "Sam" and swatch.get_active()
          and win.a["accent"] == "34d399" and win.use_checks["coding"].get_active() and win.upd["ask"].get_active()
          and win.auto_rows["suggest"].get_active() and win.a["autonomy"] == "suggest")
    show(win, "done")
    press(win, "Escape")
    settle(.3)
    check("on the last step, with no Back, Escape does nothing", not win.back.get_visible()
          and win.stack.get_visible_child_name() == "done" and untouched())
    print(f"scale {scale}x: {passes[0]} passed, {len(fails)} failed")
    win.destroy()


with patch.dict(os.environ, PRIME_NO_LIVE="1", PRIME_FAKE_ENCRYPTED="no", PRIME_NO_GSETTINGS="1",
                PRIME_DETECT="gpu:amd gpu:discrete bluetooth vram:16"):
    g = runpy.run_path(path, run_name="welcome")
    gui = g["gui"]
    try:
        with patch.dict(gui.__globals__, settings=Mock(), apply_answers=Mock(return_value=[]),
                        current_autonomy=lambda: "auto-user"), \
                patch.object(Adw.Application, "run", exercise), \
                patch("threading.Thread.start", lambda thread: None):
            gui()
    except Exception:
        traceback.print_exc()
        fails.append("crashed")
sys.exit(1 if fails else 0)
PY
rc=0
for scale in 1 2; do
    echo "== Welcome at small sizes, display scale ${scale}x"
    env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u XAUTHORITY \
        HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" \
        GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GDK_SCALE=$scale LANG=C.UTF-8 \
        timeout 80 xvfb-run -a -s "-screen 0 1280x1024x24" python3 -B "$T/check.py" "$W" 2>"$T/err-$scale" \
        || { rc=1; grep -E 'Traceback|Error|CRITICAL' "$T/err-$scale" | head -5; }
    # GTK says so when a window is given less room than its contents need
    if grep -E 'too small|exceeds|Allocation.*smaller|CRITICAL' "$T/err-$scale" | head -5 | grep .; then
        echo "  FAIL  GTK warned about sizes at ${scale}x"; rc=1
    fi
done
[ $rc = 0 ] && echo "ALL PASSED" || echo "FAILED"
exit $rc

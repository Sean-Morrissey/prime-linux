#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Accessibility in Settings, clicked for real in Xvfb, every effect read back where
# the desktop reads it: text size and pointer size from the GTK settings Prime
# writes (gsettings in a keyfile, settings.ini) and the theme Hyprland sources;
# high contrast and reduce motion from the theme and the Hyprland block; the
# screen reader from a stand-in Orca the real prime-screen-reader starts and
# stops; zoom from a stand-in hyprctl. Then what a screen reader and a keyboard
# get: every control on every page has a spoken name (read over AT-SPI, as Orca
# does), and Tab — real key presses — goes from the sidebar straight to the page
# and through it in order. Nothing on this desktop changes (HOME is temporary,
# no Hyprland is touched). Real Hyprland effects: tests/vm/accessibility/.
#   bash tests/check-settings-accessibility.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xdotool >/dev/null || { echo "needs xdotool"; exit 1; }
bus=""; for b in /usr/lib/at-spi-bus-launcher /usr/libexec/at-spi-bus-launcher /usr/lib/at-spi2-core/at-spi-bus-launcher; do
    [ -x "$b" ] && { bus=$b; break; }; done
reg=""; for r in /usr/lib/at-spi2-registryd /usr/libexec/at-spi2-registryd /usr/lib/at-spi2-core/at-spi2-registryd; do
    [ -x "$r" ] && { reg=$r; break; }; done
[ -n "$bus" ] && [ -n "$reg" ] || { echo "needs at-spi2-core (bus launcher and registry)"; exit 1; }
tmp=$(mktemp -d)
cleanup() {
    if [ -f "$tmp/orca.pid" ]; then kill "$(cat "$tmp/orca.pid")" 2>/dev/null || true; fi
    # The private bus can exit a little before GVfs releases its mount.
    rm -rf --one-file-system "$tmp" 2>/dev/null || { sleep 1; rm -rf --one-file-system "$tmp"; }
}
trap cleanup EXIT
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
# a stand-in Orca: a process called orca (no speech), its pid kept for pgrep/pkill below
stub orca 'echo $$ > "$HOME/orca.pid"; echo "orca $*" >> "$HOME/orca.log"; while :; do sleep 1; done'
stub pgrep 'case " $* " in *" -x orca "*) [ -f "$HOME/orca.pid" ] && kill -0 "$(cat "$HOME/orca.pid")" 2>/dev/null ;; *) exit 1 ;; esac'
stub pkill 'echo "pkill $*" >> "$HOME/pkill.log"
case " $* " in *" -x orca "*) [ -f "$HOME/orca.pid" ] && kill "$(cat "$HOME/orca.pid")" 2>/dev/null; rm -f "$HOME/orca.pid" ;; esac; true'
# zoom: the stand-in keeps cursor:zoom_factor in a file
stub hyprctl 'z="$HOME/zoom"; [ -f "$z" ] || echo 1.0 > "$z"
case "$*" in
  "-j getoption cursor:zoom_factor") printf "{\"option\":\"cursor:zoom_factor\",\"float\":%s}\n" "$(cat "$z")" ;;
  "version -j") echo "{\"tag\":\"v0.56.0\"}" ;;
  "keyword cursor:zoom_factor "*) echo "$3" > "$z" ;;
  *keyword*|*dispatch*|*reload*|*setcursor*|*eval*) echo "hyprctl $*" >> "$HOME/leak.log" ;;   # a change
esac'
stub notify-send ':'
stub swaync-client ':'

cat > "$tmp/atspi.py" <<'PY'
"""What a screen reader sees: names of the focusable controls on the page, or the
focused object. Runs outside the app (AT-SPI calls back into it)."""
import json, sys, gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
ROLES = {"button", "push button", "toggle button", "switch", "combo box", "slider", "entry", "check box",
         "spin button", "link", "radio button", "text", "password text", "menu button"}
desk = Atspi.get_desktop(0)
app = desk.get_child_at_index(desk.get_child_count() - 1)
def kids(o):
    for i in range(o.get_child_count()):
        c = o.get_child_at_index(i)
        if c is not None:
            yield c
if sys.argv[1] == "watch":                 # every focus change, as a screen reader hears of it
    def moved(ev):
        if ev.detail1 == 1:
            try:
                print(json.dumps([ev.source.get_role_name(), ev.source.get_name()]), flush=True)
            except Exception:              # noqa: BLE001 — the object can be gone already
                pass
    listener = Atspi.EventListener.new(moved)
    listener.register("object:state-changed:focused")
    print("ready", flush=True)
    Atspi.event_main()
else:                                      # "serve": one walk of the page per line on stdin
  for _line in sys.stdin:
    app = desk.get_child_at_index(desk.get_child_count() - 1)
    out, panes = [], [0]
    def walk(o):                           # every call is a round trip: ask only what's needed
        role = o.get_role_name()
        if role == "scroll pane":
            panes[0] += 1                  # the sidebar's (skipped), then the page's
            if panes[0] == 1:
                return
        if panes[0] >= 1 and role in ROLES:
            st = o.get_state_set()
            if st.contains(Atspi.StateType.FOCUSABLE) and st.contains(Atspi.StateType.SHOWING):
                out.append([role, o.get_name() or ""])
        for c in kids(o):
            walk(c)
    walk(app)
    print(json.dumps(out), flush=True)
PY

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=keyfile GTK_A11Y=atspi NO_AT_BRIDGE=0 LANG=C.UTF-8 \
    ATSPI_HELPER="$tmp/atspi.py" \
    timeout 600 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" \
    bash -c '"$1" --launch-immediately >/dev/null 2>&1 & sleep 1; "$2" >/dev/null 2>&1 & sleep 1; exec /usr/bin/python3 -B - "$3"' _ "$bus" "$reg" "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import configparser, faulthandler, html, json, os, re, runpy, subprocess, sys, time, traceback
faulthandler.dump_traceback_later(580, exit=True)   # a hang says where it is
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("GdkX11", "4.0")
from gi.repository import Adw, GdkX11, Gio, GLib, Gtk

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

GLib.timeout_add(10, lambda: True)          # a heartbeat, so a blocking iteration still checks often

def wait(until, seconds=15):
    # block in the main loop rather than sleep: AT-SPI's calls into this app are
    # answered as they arrive (thousands per page walk)
    ctx = GLib.MainContext.default()
    end = time.monotonic() + seconds
    while not until():
        assert time.monotonic() < end, "No GUI response"
        ctx.iteration(True)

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

class Controls:
    """The page's focusable controls and their names over AT-SPI, from a helper process
    (AT-SPI calls back into this one, so it must keep answering meanwhile)."""
    def __init__(self):
        self.p = subprocess.Popen([sys.executable, os.environ["ATSPI_HELPER"], "serve"], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True)
        os.set_blocking(self.p.stdout.fileno(), False)

    def now(self):
        self.p.stdin.write("walk\n")
        self.p.stdin.flush()
        got = []
        wait(lambda: got.append(self.p.stdout.readline()) or got[-1], 60)
        return json.loads(got[-1])

    def stop(self):
        self.p.kill()

class FocusWatch:
    """The focus as AT-SPI reports it, from a helper that listens for focus events."""
    def __init__(self):
        self.p = subprocess.Popen([sys.executable, os.environ["ATSPI_HELPER"], "watch"], stdout=subprocess.PIPE,
                                  text=True)
        os.set_blocking(self.p.stdout.fileno(), False)
        self.lines = []
        wait(lambda: self._read() or "ready" in self.lines, 30)
        self.lines.clear()

    def _read(self):
        for line in iter(self.p.stdout.readline, ""):
            self.lines.append(line.strip())

    def after(self, key):
        """Press a key; the object that gets the focus because of it."""
        self._read()
        self.lines.clear()
        subprocess.run(["xdotool", "key", key], check=True)
        wait(lambda: self._read() or self.lines, 10)
        settle(.15)
        self._read()
        return json.loads(self.lines[-1])

    def stop(self):
        self.p.kill()

def gset(key):
    """A desktop setting as the GTK apps read it (the keyfile gsettings writes)."""
    kf = home / ".config/glib-2.0/settings/keyfile"
    c = configparser.ConfigParser(interpolation=None)
    c.read(kf)
    sec = "org/gnome/desktop/interface" if key != "screen-reader-enabled" else "org/gnome/desktop/a11y/applications"
    return c.get(sec, key, fallback=None)

def ini(key):
    c = configparser.ConfigParser(interpolation=None)
    c.read(home / ".config/gtk-4.0/settings.ini")
    return c.get("Settings", key, fallback=None)

def resolved():
    return json.loads((home / ".config/prime/theme/resolved.json").read_text())

def theme_var(name):
    m = re.search(rf"^\${name} = (.*)$", (home / ".config/prime/theme/hyprland.conf").read_text(), re.M)
    return m.group(1).strip() if m else None

def block():
    t = (home / ".config/hypr/hyprland.conf").read_text()
    m = re.search(r">>> Prime settings >>>(.*?)<<< Prime settings", t, re.S)
    return m.group(1) if m else ""

def orca_running():
    f = home / "orca.pid"
    if not f.exists():
        return False
    try:
        os.kill(int(f.read_text()), 0)
        return True
    except (OSError, ValueError):
        return False

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeA11yUI")
subprocess.run(["prime-theme", "--apply"], check=True, capture_output=True)   # a desktop's theme, as installed

def audit(win):
    win.set_default_size(1080, 1100)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), real_toast(text))[1]
    page = lambda: win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.PreferencesRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def row(title):
        return rows()[title][0]
    def sub(title):
        return html.unescape(row(title).get_subtitle() or "")
    def labels(r):
        m = r.get_model()
        return [m.get_string(i) for i in range(m.get_n_items())]
    def pick(title, label, wait_s=.3):
        r = row(title)
        r.set_selected(labels(r).index(label))
        settle(wait_s)
    def show():
        win.show("accessibility")
        settle(.4)

    show()
    for t in ("Screen reader", "High contrast", "Text size", "Pointer size", "Reduce motion", "Zoom"):
        assert t in rows(), (t, list(rows()))
    assert "Super+Alt+=" in sub("Zoom") and "Super+Alt+-" in sub("Zoom") and "Super+Alt+0" in sub("Zoom"), sub("Zoom")
    passed("the page has every basic: reader, contrast, text, pointer, motion and zoom — with zoom's real keys (Super+Alt+=)")
    capture(win, "accessibility-page")

    # ── text size ────────────────────────────────────────────────────────
    base_font, base_pt = gset("font-name"), resolved()["fonts"]["ui_pt"]
    pick("Text size", "Larger")
    big_pt = resolved()["fonts"]["ui_pt"]
    assert big_pt > base_pt and gset("font-name") == f"'Inter {big_pt}'" and ini("gtk-font-name") == f"Inter {big_pt}", \
        (base_pt, big_pt, gset("font-name"), ini("gtk-font-name"))
    passed(f"Text size › Larger: apps get Inter {big_pt} (was {base_pt}) in gsettings and GTK's settings.ini")
    pick("Text size", "Default")
    assert resolved()["fonts"]["ui_pt"] == base_pt and gset("font-name") == base_font
    show(); assert labels(row("Text size"))[row("Text size").get_selected()] == "Default"
    passed("…and back to Default: the same font size as before, and the page says Default")

    # ── pointer size ─────────────────────────────────────────────────────
    pick("Pointer size", "Extra large (40)")
    assert theme_var("prime_cursor_size") == "40" and gset("cursor-size") == "40", (theme_var("prime_cursor_size"), gset("cursor-size"))
    passed("Pointer size › Extra large: 40 in the theme Hyprland sources and in gsettings (GTK apps)")
    env_conf = Path("layer/default/hypr/env.conf").read_text()
    auto = Path("layer/default/hypr/autostart.conf").read_text()
    assert "XCURSOR_SIZE,$prime_cursor_size" in env_conf and "setcursor $prime_cursor_theme $prime_cursor_size" in auto
    passed("…and sign-in reads it: the cursor size and setcursor use $prime_cursor_size (they were fixed at 24)")
    pick("Pointer size", "Normal (24)")
    assert theme_var("prime_cursor_size") == "24" and gset("cursor-size") == "24"
    passed("…back to Normal (24)")

    # ── high contrast ────────────────────────────────────────────────────
    row("High contrast").set_active(True)
    settle(.3)
    r = resolved()
    assert r["mode"] == "high-contrast" and theme_var("prime_cursor_size") == "24", (r["mode"], theme_var("prime_cursor_size"))
    passed("High contrast: the theme is high-contrast everywhere; the pointer size you chose (24) stays yours")
    capture(win, "accessibility-high-contrast")
    row("High contrast").set_active(False)
    settle(.3)
    assert resolved()["mode"] == "dark" and theme_var("prime_cursor_size") == "24"
    passed("…off: back to dark")

    # ── reduce motion ────────────────────────────────────────────────────
    row("Reduce motion").set_active(True)
    settle(.3)
    b = block()
    assert re.search(r"animations \{\s*enabled = false", b) and re.search(r"blur \{\s*enabled = false", b), b
    assert ini("gtk-enable-animations") == "0" and resolved()["reduce_motion"] is True
    passed("Reduce motion: Hyprland's animations and blur off, and GTK apps' animations off")
    row("Reduce motion").set_active(False)
    settle(.3)
    assert "animations" not in block() or re.search(r"animations \{\s*enabled = true", block()), block()
    assert ini("gtk-enable-animations") == "1"
    passed("…off: animations back")

    # ── zoom ─────────────────────────────────────────────────────────────
    z = row("Zoom")
    assert z.level.get_label() == "100%" and not z.zoom_out.get_sensitive()
    z.zoom_in.emit("clicked"); settle(.5)
    assert (home / "zoom").read_text().strip() == "1.50" and z.level.get_label() == "150%" and z.zoom_out.get_sensitive()
    passed("Zoom +: the screen zooms to 150% (cursor:zoom_factor) and the row shows it")
    for _ in range(9):
        if z.zoom_in.get_sensitive():
            z.zoom_in.emit("clicked"); settle(.3)
    assert z.level.get_label() == "500%" and not z.zoom_in.get_sensitive()
    for _ in range(9):
        if z.zoom_out.get_sensitive():
            z.zoom_out.emit("clicked"); settle(.3)
    assert (home / "zoom").read_text().strip() in ("1.00", "1.0") and z.level.get_label() == "100%"
    passed("…up to 500% at most, and − all the way back to 100%")

    # ── screen reader ────────────────────────────────────────────────────
    row("Screen reader").set_active(True)
    settle(.3)
    assert orca_running() and gset("screen-reader-enabled") == "true"
    show(); assert row("Screen reader").get_active()
    passed("Screen reader on: Orca is running, apps are told (screen-reader-enabled), and the page reads it back")
    row("Screen reader").set_active(False)
    settle(.3)
    assert not orca_running() and gset("screen-reader-enabled") == "false"
    passed("…off: Orca stopped, and apps are told")

    # ── reset ────────────────────────────────────────────────────────────
    pick("Text size", "Large"); pick("Pointer size", "Large (32)")
    row("Reduce motion").set_active(True); settle(.3)
    row("Screen reader").set_active(True); settle(.3)
    z = row("Zoom"); z.zoom_in.emit("clicked"); settle(.5)
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "accessibility"})
    settle(1)
    got = (ok_, msg, resolved()["fonts"]["ui_pt"], theme_var("prime_cursor_size"), resolved()["reduce_motion"], orca_running())
    assert got[2:] == (base_pt, "24", False, True), got
    passed("Reset: text, pointer and motion back to normal; the screen reader is left on (whoever uses it keeps it)")
    show()
    row("Screen reader").set_active(False)
    settle(2)

    # ── a screen reader's view: names on every page ──────────────────────
    nameless, total, ctl = {}, 0, Controls()
    for pid, *_ in settings["PAGES"]:
        win.show(pid)
        settle(.4)
        items = ctl.now()
        total += len(items)
        bad = [i for i in items if not i[1].strip()]
        if bad:
            nameless[pid] = bad
    ctl.stop()
    assert total > 250 and not nameless, nameless
    passed(f"over AT-SPI (as Orca reads it) every one of {total} controls on the {len(settings['PAGES'])} pages has a name")

    # ── the keyboard: Tab from the sidebar into the page, in order ───────
    (home / "zoom").write_text("1.50\n")      # zoomed in a little, so both zoom buttons can be used
    show()
    xid = GdkX11.X11Surface.get_xid(win.get_surface())
    subprocess.run(["xdotool", "windowfocus", "--sync", str(xid)], check=True)
    fw = FocusWatch()
    win.rows["accessibility"].grab_focus()
    settle(.3)
    order = [tuple(fw.after("Tab")) for _ in range(8)]
    names = [n for _r, n in order]
    # the Zoom row is a stop of its own: a screen reader reads its keys there
    want = ["Screen reader", "High contrast", "Text size", "Pointer size", "Reduce motion", "Zoom", "Zoom out", "Zoom in"]
    assert names == want, order
    passed("one Tab from the sidebar lands on the page's first control, then each control once, top to bottom: "
           + " → ".join(want))
    win.rows["accessibility"].grab_focus(); settle(.2)
    assert fw.after("shift+Tab") == ["entry", "Find a setting"]
    passed("Shift+Tab from the sidebar goes back to Find a setting")
    win.rows["accessibility"].grab_focus(); settle(.2)
    assert fw.after("Down") == ["list item", "Apps"]
    passed("arrows still move within the sidebar (Down: Accessibility → Apps)")
    fw.stop()

    # ── not installed ────────────────────────────────────────────────────
    bare = home / "bare-bin"                    # a PATH with no Orca anywhere on it
    bare.mkdir(exist_ok=True)
    for t in ("dirname", "readlink", "pgrep"):
        (bare / t).symlink_to(subprocess.run(["sh", "-c", f"command -v {t}"], capture_output=True,
                                             text=True).stdout.strip())
    r = subprocess.run(["/bin/bash", "layer/bin/prime-screen-reader", "--status"], capture_output=True, text=True,
                       env={"PATH": str(bare), "HOME": str(home)})
    assert r.stdout.strip() == "missing", r
    g = settings["gui"].__globals__             # the page asks prime-screen-reader; it answers "missing"
    real_sh = g["sh"]
    g["sh"] = lambda *a, **k: "missing" if a[:2] == ("prime-screen-reader", "--status") else real_sh(*a, **k)
    show()
    g["sh"] = real_sh
    assert "installs it first" in sub("Screen reader") and not row("Screen reader").get_active()
    passed("without Orca installed it's reported missing, and the row says turning it on installs it first")
    assert not (home / "leak.log").exists(), (home / "leak.log").read_text()
    passed("nothing asked Hyprland to change anything except the stand-in zoom")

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

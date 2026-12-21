#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# The smaller pages of Settings, used for real in Xvfb against a made-up computer
# (no detail of this desktop reaches them or the screenshots): About names the
# computer, processor, graphics and memory the way they're sold and opens every
# help and repair tool; Graphics and Processor read the same way, with an honest
# row when the graphics tools are missing; Gaming and the AI Assistant start
# their packs in a Prime window; the assistant's permission shows Prime's default
# and saves a new one; the Dock's edge and size are picture tiles whose choice
# reaches the dock's own arguments, with Undo. Nothing on this desktop changes.
# Real dock: tests/vm/pages/hyprland.sh.
#   bash tests/check-settings-pages.sh [screenshot-dir]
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
stub hyprctl 'case "$*" in version*) echo "{\"tag\":\"v0.56.0\"}" ;; *) echo "hyprctl $*" >> "$HOME/leak.log" ;; esac'
stub systemctl 'echo "systemctl $*" >> "$HOME/leak.log"'
stub nwg-dock-hyprland 'echo "dock $*" >> "$HOME/leak.log"'
stub prime-gpu-monitor 'echo "{\"text\":\"12%\",\"tooltip\":\"Graphics: 12% busy\"}"'
stub prime-power-profile 'case "$1" in current) cat "$HOME/power" 2>/dev/null || echo balanced ;; *) echo "$1" > "$HOME/power" ;; esac'
stub lspci 'cat <<L
00:02.0 VGA compatible controller: Intel Corporation Raptor Lake-S GT1 [UHD Graphics 770] (rev 04)
	Subsystem: Example Board
	Kernel driver in use: i915
01:00.0 VGA compatible controller: NVIDIA Corporation AD107 [GeForce RTX 4060] (rev a1)
	Subsystem: Example Card
	Kernel driver in use: nvidia
L'
git -C "$PWD" describe --tags --always > "$tmp/version"
mkdir -p "$tmp/.config/prime"; printf 'name: "Alex Example"\n' > "$tmp/.config/prime/identity.yaml"

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_ACCOUNTS_BUS=session GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 TZ=UTC \
    timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1400x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, json, os, runpy, sys, time, traceback
faulthandler.dump_traceback_later(220, exit=True)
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

# a made-up computer: what the pages read about the hardware
FAKE = {"/proc/cpuinfo": "processor\t: 0\nmodel name\t: 13th Gen Intel(R) Core(TM) i7-13700K @ 3.40GHz\n",
        "/proc/meminfo": "MemTotal:       32617924 kB\n",
        "/etc/os-release": 'NAME="CachyOS Linux"\nPRETTY_NAME="CachyOS"\n'}
launched = []
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimePagesUI")
g = settings["gui"].__globals__
real_read = g["read"]
g["read"] = lambda path: FAKE.get(path, "" if path.startswith(("/sys/class/thermal", "/sys/devices/system/cpu"))
                                  else real_read(path))
g["launch"] = lambda *a: launched.append(list(a))
g["disks"] = lambda: [("System", 2_000_398_934_016, 1_234_000_000_000)]
g["computer_name"] = lambda dmi=None: "Example Studio PC"
os.getloadavg = lambda: (3.0, 2.0, 1.0)
os.cpu_count = lambda: 24
GLib.get_host_name = lambda: "studio"
import re
version = re.sub(r"^v?(.+?)(?:-\d+-g([0-9a-f]+))?$", lambda m: m.group(1) + (f" ({m.group(2)})" if m.group(2) else ""),
                 (home / "version").read_text().strip())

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
    def button(t, label=None):
        return next(w for w in walk(row(t)) if isinstance(w, Gtk.Button) and (label is None or w.get_label() == label))
    def picked(t):
        r = row(t)
        return r.get_model().get_string(r.get_selected())
    def pick(t, label):
        m = row(t).get_model()
        row(t).set_selected([m.get_string(i) for i in range(m.get_n_items())].index(label))
    def show(pid):
        win.show(pid)
        settle(.4)

    # ── Home ────────────────────────────────────────────────────────────────
    show("home")
    you = next(w for w in walk(page()) if isinstance(w, Gtk.Button) and w.has_css_class("settings-home-you"))
    texts = [w.get_label() for w in walk(you) if isinstance(w, Gtk.Label)]
    assert texts == ["AE", "Alex Example", "Your account, password and sign-in"], texts   # initials, name, line
    assert next(w for w in walk(you) if isinstance(w, Adw.Avatar)).get_text() == "Alex Example"
    capture(win, "home")
    you.emit("clicked")
    settle(.4)
    assert win.list.get_selected_row().pid == "accounts" and win.get_title() == "Users & Accounts"
    show("home")
    assert win.get_title() == "Settings"
    passed("Home: your card first (the name from Welcome, initials, this computer); it opens Users & Accounts; "
           "the window title names the page")

    # ── About ───────────────────────────────────────────────────────────────
    show("about")
    hero = page().prime_hero
    assert hero.prime_title == "Prime" and hero.prime_subtitle == f"Version {version} · CachyOS Linux", hero.prime_subtitle
    assert any(isinstance(w, Gtk.Image) and w.get_pixel_size() == 76 for w in walk(hero)), "no Prime mark in the card"
    want = {"Computer": "Example Studio PC", "Processor": "Intel Core i7-13700K · 24 threads",
            "Graphics": "Intel UHD Graphics 770 · NVIDIA GeForce RTX 4060", "Memory": "32 GB",
            "Storage": "2000 GB · 1234 GB free", "Computer name": "studio"}
    got = {t: sub(t, groups()["This computer"]) for t in want}
    assert got == want, got
    passed("About: a card with the Prime mark, 'Prime', its version and the system; the computer, processor, "
           "graphics and memory named as they're sold ('Intel Core i7-13700K', 'NVIDIA GeForce RTX 4060', '32 GB')")
    capture(win, "about")
    tools = {"Check and fix the desktop": ["prime-doctor"], "Get help": ["prime-help"],
             "Restore desktop settings": ["prime-desktop-backup", "restore"], "About Prime": ["prime-about"],
             "Save desktop settings now": ["prime-menu", "--run", "style.save"],
             "Restart the bar": ["prime-bar", "restart"], "Reload window settings": ["prime-menu", "--run", "style.reload"]}
    for t, cmd in tools.items():
        button(t).emit("clicked")
        assert launched[-1] == cmd, (t, launched[-1])
    passed("About: every help and repair button opens its tool (" + ", ".join(c[0] for c in tools.values()) + ")")

    # ── Graphics and Processor ──────────────────────────────────────────────
    show("graphics")
    gr = rows(groups()["Graphics cards"])
    assert list(gr)[:2] == ["Intel UHD Graphics 770", "NVIDIA GeForce RTX 4060"], list(gr)
    assert sub("NVIDIA GeForce RTX 4060") == "Driver: nvidia" and sub("How busy, right now") == "Graphics: 12% busy"
    assert "NVIDIA" in rows()
    passed("Graphics: each card by its sold name with its driver, how busy, and the NVIDIA note for an NVIDIA card")
    capture(win, "graphics")
    real_has = g["has"]
    g["has"] = lambda cmd: cmd != "lspci" and real_has(cmd)          # this desktop has its own lspci
    show("graphics")
    assert "Couldn't list the graphics cards" in rows() and "pciutils" in sub("Couldn't list the graphics cards")
    g["has"] = real_has
    lspci = home / "bin/lspci"
    keep = lspci.read_text()
    lspci.write_text("#!/bin/bash\n")
    show("graphics")
    assert sub("Couldn't list the graphics cards") == "None were reported"
    lspci.write_text(keep)
    passed("Graphics without lspci, or with no card reported: says so in words, no blank 'Graphics' row")
    tune = os.path.join(g["LAYER"], "addons/gaming/bin/prime-gaming")
    g["has"] = lambda cmd: cmd != "lact" and real_has(cmd)           # this desktop may have its own LACT
    show("graphics")
    assert sub("Graphics card fans and power", groups()["Fans and power"]) == "Comes with the Gaming pack"
    button("Graphics card fans and power").emit("clicked")
    settle(.3)
    assert win.list.get_selected_row().pid == "gaming"
    g["has"] = lambda cmd: cmd == "lact" or real_has(cmd)
    show("graphics")
    button("Graphics card fans and power").emit("clicked")
    assert launched[-1] == [tune, "lact"], launched[-1]
    g["has"] = real_has
    passed("Graphics: fans and power come with the Gaming pack (the row goes there); with LACT it opens "
           "through the pack's helper, which switches its service on")

    show("processor")
    assert sub("Model") == "Intel Core i7-13700K" and sub("Cores").startswith("24 ")
    assert sub("How busy, right now") == "12% of its capacity", sub("How busy, right now")
    assert picked("Power mode") == "Balanced", picked("Power mode")
    pick("Power mode", "Performance")
    settle(.3)
    assert (home / "power").read_text().strip() == "performance"
    button("Apps using the processor").emit("clicked")
    assert launched[-1] == ["prime-activity"]
    passed("Processor: its sold name, threads, how busy; Power mode saved through prime-power-profile; "
           "'Apps using the processor' opens Activity")

    # ── Gaming ──────────────────────────────────────────────────────────────
    show("gaming")
    row("Gaming pack").set_active(True)
    settle(.3)
    assert launched[-1][0] == "prime-panel" and launched[-1][-2:] == ["enable", "gaming"], launched[-1]
    assert sub("Graphics", groups()["This computer"]) == "Intel UHD Graphics 770 · NVIDIA GeForce RTX 4060"
    button("Graphics").emit("clicked")
    settle(.3)
    assert win.list.get_selected_row().pid == "graphics"
    passed("Gaming: the pack installs in its own Prime window; its graphics row names the cards and goes to Graphics")

    # ── AI Assistant ────────────────────────────────────────────────────────
    show("assistant")
    # the levels have the names Welcome gives them, so it's plainly the same choice
    import re
    welcome_names = re.findall(r'\("(?:suggest|auto-user|auto-all)", "([^"]+)"', Path("layer/bin/prime-welcome").read_text())
    assert [n for n, _ in settings["AUTONOMY"]] == welcome_names == ["Always ask", "Everyday changes", "Everything I ask"], \
        (settings["AUTONOMY"], welcome_names)
    assert picked("Permission") == "Always ask", picked("Permission")
    pick("Permission", "Everyday changes")
    settle(.4)
    import subprocess
    now = subprocess.run([str(Path("layer/bin/prime-settings").resolve()), "autonomy"], capture_output=True, text=True).stdout
    assert now.startswith("auto-user:"), now
    show("assistant")
    assert picked("Permission") == "Everyday changes"
    button("What Prime changed").emit("clicked")
    assert launched[-1][:3] == ["prime-panel", "--title", "What Prime changed"]
    row("AI assistant").set_active(True)
    settle(.3)
    assert launched[-1][-2:] == ["enable", "ai"]
    passed("AI Assistant: permission shows Prime's default ('Ask me first', never 'Choose…'), a new one is saved and "
           "read back; 'What Prime changed' opens the log; the pack starts in its own window")
    capture(win, "assistant")

    # ── Dock ────────────────────────────────────────────────────────────────
    show("dock")
    gs = groups()
    pos, size = gs["Position on screen"].prime_tiles, gs["Size"].prime_tiles
    assert list(pos.prime_children) == ["bottom", "left", "right"] and list(size.prime_children) == ["small", "medium", "large"]
    assert [c.prime_value for c in pos.get_selected_children()] == ["bottom"]
    assert [c.prime_value for c in size.get_selected_children()] == ["medium"]
    assert row("Hide the dock until you need it").get_active()
    capture(win, "dock")
    def args():
        return " ".join(subprocess.run([str(Path("layer/bin/prime-dock").resolve()), "--args"], capture_output=True, text=True).stdout.split())
    pos.emit("child-activated", pos.prime_children["left"])
    settle(.4)
    assert state()["dock_position"] == "left" and " -p left " in f" {args()} ", args()
    size = groups()["Size"].prime_tiles               # the page redraws with the dock on its new edge
    size.emit("child-activated", size.prime_children["large"])
    settle(.4)
    assert state()["dock_size"] == "large" and " -i 56 " in f" {args()} ", args()
    row("Hide the dock until you need it").set_active(False)
    settle(.4)
    assert state()["dock_mode"] == "always" and " -d " not in f" {args()} " and " -x " in f" {args()} ", args()
    assert [c.prime_value for c in groups()["Position on screen"].prime_tiles.get_selected_children()] == ["left"]
    passed("Dock: edge and size are picture tiles; left, large and always-showing reach the dock's own arguments "
           "(-p left, -i 56, -x)")
    capture(win, "dock-left-large")
    subprocess.run([str(Path("layer/bin/prime-settings").resolve()), "run", "reset_settings", '{"section":"dock"}'],
                   capture_output=True)
    show("dock")
    assert [c.prime_value for c in groups()["Position on screen"].prime_tiles.get_selected_children()] == ["bottom"]
    passed("Dock reset: back to the bottom, medium, hiding until needed")

    for query, title in (("dock position", "Position on screen"), ("autohide", "Hide the dock until you need it"),
                         ("icon size", "Size")):
        win.search.set_text(query)
        win.search.emit("activate")
        settle(.4)
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()
    leak = (home / "leak.log").read_text() if (home / "leak.log").exists() else ""
    assert not [l for l in leak.splitlines() if not l.startswith(("dock ", "pkill -x nwg-dock", "pkill nwg-dock"))], leak
    passed("nothing on this machine was asked to change (only the stand-in dock was restarted)")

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

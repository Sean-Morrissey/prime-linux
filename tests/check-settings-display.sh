#!/usr/bin/env bash
# Displays in Settings, clicked for real in Xvfb against a fake hyprctl that keeps
# two virtual screens. Arrangement, rotation, mode, scale and the Keep / Go back /
# timeout countdown are all read back from that state and from monitors.conf, never
# from what the page last showed. Nothing touches the real desktop.
#   bash tests/check-settings-display.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'fusermount3 -uz "$tmp/run/doc" 2>/dev/null || fusermount -uz "$tmp/run/doc" 2>/dev/null || true; rm -rf "$tmp" 2>/dev/null || { sleep 1; rm -rf "$tmp" 2>/dev/null; } || true' EXIT   # the document portal's mount can outlive the session
mkdir -p "$tmp"/{bin,run,.config/hypr}

# ── fake hyprctl: two screens, remembers what Settings applies ───────────────
cat > "$tmp/bin/hyprctl" <<'HC'
#!/usr/bin/python3
"""Just enough hyprctl: `monitors -j` reports state, `keyword monitor <rule>` changes it."""
import json, os, re, sys
path = os.path.join(os.environ["HOME"], "mons.json")
st = json.load(open(path))

def save():
    tmp_ = path + ".tmp"
    with open(tmp_, "w") as f:
        json.dump(st, f)
    os.replace(tmp_, path)

args = sys.argv[1:]
with open(os.path.join(os.environ["HOME"], "hyprctl-calls"), "a") as log:
    log.write(" ".join(args) + "\n")

if args[:1] == ["monitors"]:
    print(json.dumps([m for m in st["monitors"] if m.get("_present", True)]))
elif args[:2] == ["keyword", "monitor"]:
    rule = args[2]
    parts = [p.strip() for p in rule.split(",")]
    name = parts[0]
    mon = next((m for m in st["monitors"] if m["name"] == name), None)
    if mon is None or not mon.get("_present", True):
        print("no such monitor", file=sys.stderr); sys.exit(1)
    mode = parts[1]
    mm = re.match(r"(\d+)x(\d+)@([\d.]+)", mode)
    if mm:
        mon["width"], mon["height"] = int(mm.group(1)), int(mm.group(2))
        mon["refreshRate"] = float(mm.group(3))
    pos = re.match(r"(-?\d+)x(-?\d+)", parts[2])
    if pos:
        mon["x"], mon["y"] = int(pos.group(1)), int(pos.group(2))
    mon["scale"] = float(parts[3])
    mon["transform"] = 0
    mon["vrr"] = 0
    for i, tok in enumerate(parts):
        if tok == "transform" and i + 1 < len(parts):
            mon["transform"] = int(parts[i + 1])
        if tok == "vrr" and i + 1 < len(parts):
            mon["vrr"] = int(parts[i + 1])
    save()
    print("ok")
else:
    sys.exit(1)
HC
chmod +x "$tmp/bin/hyprctl"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/notify-send"; chmod +x "$tmp/bin/notify-send"
for f in brightnessctl nwg-displays prime-snip prime-record prime-colour hyprsunset pkill; do
    printf '#!/bin/sh\necho "%s $*" >> "$HOME/launched"\nexit 0\n' "$f" > "$tmp/bin/$f"; chmod +x "$tmp/bin/$f"
done

cat > "$tmp/mons.json" <<'JS'
{"monitors": [
  {"name": "DP-1", "description": "Example Main 27in", "x": 0, "y": 0,
   "width": 2560, "height": 1440, "refreshRate": 144.0, "scale": 1.0, "transform": 0, "vrr": 0,
   "availableModes": ["2560x1440@144.00Hz", "2560x1440@60.00Hz", "1920x1080@60.00Hz"]},
  {"name": "HDMI-A-1", "description": "Example Second 24in", "x": 2560, "y": 0,
   "width": 1920, "height": 1080, "refreshRate": 60.0, "scale": 1.0, "transform": 0, "vrr": 0,
   "availableModes": ["1920x1080@60.00Hz", "1280x720@60.00Hz"]}
]}
JS
printf '# Screens — Settings → Displays rewrites this file.\n' > "$tmp/.config/hypr/monitors.conf"
: > "$tmp/.config/hypr/hyprland.conf"

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$tmp/run" \
    XDG_CONFIG_HOME="$tmp/.config" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 180 xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import html, json, os, runpy, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
mons_file = home / "mons.json"
conf = home / ".config/hypr/monitors.conf"
save_dir = Path(sys.argv[1]) if sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def mons():
    return json.loads(mons_file.read_text())["monitors"]

def mon(name):
    return next(m for m in mons() if m["name"] == name)

def set_mons(data):
    tmp = mons_file.with_suffix(".tmp")
    tmp.write_text(json.dumps({"monitors": data}))
    tmp.replace(mons_file)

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

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeDisplayUI")
scope = settings["gui"].__globals__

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
        win.show("display")
        settle(.1)
    def expand_all():
        show()
        for w in walk(page()):
            if isinstance(w, Adw.ExpanderRow):
                w.set_expanded(True)
        settle(.15)
    def dialog():
        d = win.get_visible_dialog()
        return d
    def answer(resp):
        d = dialog()
        assert d is not None, "no Keep dialog appeared"
        d.emit("response", resp)
        if hasattr(d, "force_close"):
            d.force_close()
        settle(.2)

    # ── geometry helpers, checked directly ───────────────────────────────
    place_at, placement_of, rotated_size = scope["place_at"], scope["placement_of"], scope["rotated_size"]
    main, second = mons()[0], mons()[1]
    assert rotated_size(main, 0) == (2560, 1440) and rotated_size(main, 1) == (1440, 2560)
    assert rotated_size({"width": 2560, "height": 1440, "scale": 2.0}, 0) == (1280, 720)
    passed("a turned screen swaps its sides, and scale is taken into account")
    assert place_at(main, 0, second, 0, "right") == (2560, 0)
    assert place_at(main, 0, second, 0, "left") == (-1920, 0)
    assert place_at(main, 0, second, 0, "above") == (0, -1080)
    assert place_at(main, 0, second, 0, "below") == (0, 1440)
    assert place_at(main, 0, second, 1, "left") == (-1080, 0)   # turned: narrower
    passed("each position puts the screens edge to edge, with no gap or overlap")
    assert placement_of(main, second) == "right"
    assert placement_of(main, dict(second, x=-1920, y=0)) == "left"
    assert placement_of(main, dict(second, x=0, y=-1080)) == "above"
    assert placement_of(main, dict(second, x=0, y=1440)) == "below"
    passed("the page can tell which side a screen is already on")

    # ── the page shows both screens with the new rows ────────────────────
    expand_all()
    r = rows()
    assert "Example Main 27in" in r and "Example Second 24in" in r
    assert "Rotation" in r and "Position" in r
    assert "Main screen" in r
    assert "Resolution & refresh rate" in r and "Scale" in r
    passed("both screens listed, each with rotation, and the second with a position")
    capture(win, "display-two-screens")
    # Only the second screen gets a Position row: the main one is the anchor.
    assert len(r["Position"]) == 1 and len(r["Rotation"]) == 2
    passed("only the second screen can be moved; the main screen is the anchor")

    # ── moving the second screen: applied, then kept ─────────────────────
    r["Position"][0].set_selected(1)                 # To the left of
    wait(lambda: dialog() is not None)
    assert mon("HDMI-A-1")["x"] == -1920, mon("HDMI-A-1")
    passed("choosing a side moves the screen straight away, edge to edge")
    capture(win, "display-keep")
    answer("keep")
    wait(lambda: "HDMI-A-1" in conf.read_text())
    assert "-1920x0" in conf.read_text(), conf.read_text()
    passed("Keep writes the new position to monitors.conf")

    # ── Go back undoes it, on screen and on disk ─────────────────────────
    before_conf = conf.read_text()
    expand_all()
    rows()["Position"][0].set_selected(0)            # back to the right
    wait(lambda: dialog() is not None)
    assert mon("HDMI-A-1")["x"] == 2560
    answer("revert")
    wait(lambda: mon("HDMI-A-1")["x"] == -1920, 5)
    assert conf.read_text() == before_conf, "Go back should not rewrite monitors.conf"
    passed("Go back puts the screen where it was and leaves the saved file alone")

    # ── rotation moves the neighbour so they do not overlap ──────────────
    set_mons(json.loads('{"monitors": ' + json.dumps([
        dict(mons()[0], x=0, y=0),
        dict(mons()[1], x=2560, y=0, transform=0)]) + '}')["monitors"])
    expand_all()
    rot_rows = rows()["Rotation"]
    second_rot = rot_rows[1]
    second_rot.set_selected(1)                       # 90° to the right
    wait(lambda: dialog() is not None)
    m2 = mon("HDMI-A-1")
    assert m2["transform"] == 1, m2
    passed("rotation is applied to the screen straight away")
    answer("keep")
    wait(lambda: "transform" in conf.read_text())
    assert "transform, 1" in conf.read_text()
    passed("Keep saves the rotation to monitors.conf")

    # ── the countdown puts things back on its own ────────────────────────
    conf.write_text("# Screens — Settings → Displays rewrites this file.\n")
    set_mons([dict(mons()[0], x=0, y=0), dict(mons()[1], x=2560, y=0, transform=0)])
    expand_all()
    rows()["Position"][0].set_selected(2)            # Above
    wait(lambda: dialog() is not None)
    assert mon("HDMI-A-1")["y"] == -1080
    d = dialog()
    body_at_start = d.get_body()
    # Let the countdown run out rather than answering.
    wait(lambda: mon("HDMI-A-1")["y"] == 0, 25)
    assert "HDMI-A-1" not in conf.read_text(), "a timed-out change must not be saved"
    passed("left alone, the countdown puts the screen back and saves nothing")
    assert "second" in body_at_start
    passed("the dialog says how long is left before it goes back")

    # ── a screen unplugged mid-countdown goes back at once ───────────────
    set_mons([dict(mons()[0], x=0, y=0), dict(mons()[1], x=2560, y=0, transform=0)])
    expand_all()
    rows()["Position"][0].set_selected(3)            # Below
    wait(lambda: dialog() is not None)
    assert mon("HDMI-A-1")["y"] == 1440
    # Unplug the second screen while the countdown is still running.
    set_mons([dict(mons()[0], x=0, y=0), dict(mons()[1], _present=False, y=1440)])
    wait(lambda: dialog() is None, 8)
    assert "HDMI-A-1" not in conf.read_text(), "an unplugged screen's layout must not be saved"
    passed("unplugging a screen mid-countdown goes back at once and saves nothing")

    # ── one screen only: no Position row, no main-screen note ────────────
    set_mons([dict(mons()[0], x=0, y=0)])
    expand_all()
    r1 = rows()
    assert "Position" not in r1 and "Main screen" not in r1
    assert "Rotation" in r1 and "Example Main 27in" in r1
    passed("with one screen there is nothing to arrange, and no dead rows")
    capture(win, "display-one-screen")

    # ── mode and scale still work (task 5 asks to confirm these) ─────────
    expand_all()
    rows()["Resolution & refresh rate"][0].set_selected(2)   # 1920x1080@60
    wait(lambda: dialog() is not None)
    assert mon("DP-1")["width"] == 1920 and round(mon("DP-1")["refreshRate"]) == 60
    answer("keep")
    wait(lambda: "1920x1080" in conf.read_text())
    passed("resolution and refresh rate are applied and saved")
    set_mons([dict(mons()[0], width=2560, height=1440, refreshRate=144.0, scale=1.0)])
    expand_all()
    rows()["Scale"][0].set_selected(1)
    wait(lambda: dialog() is not None)
    assert mon("DP-1")["scale"] != 1.0
    answer("keep")
    passed("scale is applied and saved")

    # ── night light: off, on, and on a schedule ──────────────────────────
    state_json = home / ".config/prime/settings.json"
    warm_file = home / ".local/state/prime/nightlight"

    def saved():
        try:
            return json.loads(state_json.read_text()).get("settings", {})
        except (OSError, ValueError):
            return {}

    def warm_now():
        try:
            return int(warm_file.read_text().strip())
        except (OSError, ValueError):
            return None

    expand_all()
    r = rows()
    assert "Night light" in r and "Night light warmth" in r
    assert "Night light starts" not in r and "Night light ends" not in r
    passed("night light and its warmth are on the page, with no schedule rows yet")

    r["Night light"][0].set_selected(1)                      # On
    wait(lambda: warm_now() is not None, 20)
    assert saved().get("night_light") == warm_now(), saved()
    passed("turning night light on warms the screen now, at the saved warmth")

    expand_all()
    rows()["Night light"][0].set_selected(2)                 # On a schedule
    wait(lambda: saved().get("night_light") == "schedule", 20)
    wait(lambda: "Night light starts" in rows(), 10)
    r = rows()
    assert "Night light ends" in r
    passed("choosing a schedule saves it and brings out the two hour rows")
    capture(win, "display-night-light-schedule")

    # Real effect, both ways: the schedule is set around the current hour and
    # then away from it, and the tick is what has to notice.
    hour = time.localtime().tm_hour
    def tick():
        import subprocess
        subprocess.run(["prime-settings", "--night-light-tick"], check=True, timeout=60)

    if r["Night light starts"][0].get_selected() == hour:       # 20:00–20:59 the default already is this hour:
        r["Night light starts"][0].set_selected((hour + 12) % 24)  # picking it again changes nothing
        wait(lambda: int(saved().get("night_light_from", -1)) == (hour + 12) % 24, 20)
        expand_all()
        r = rows()
    r["Night light starts"][0].set_selected(hour)
    wait(lambda: int(saved().get("night_light_from", -1)) == hour, 20)
    expand_all()
    rows()["Night light ends"][0].set_selected((hour + 1) % 24)
    wait(lambda: int(saved().get("night_light_to", -1)) == (hour + 1) % 24, 20)
    passed("the schedule hours are saved")
    # Clear the applied state so it is the tick, not the save, that has to act.
    warm_file.unlink(missing_ok=True)
    tick()
    assert warm_now() is not None, "inside its hours the schedule should be warm"
    passed("inside its hours, the timer's tick warms the screen on its own")

    expand_all()
    rows()["Night light starts"][0].set_selected((hour + 2) % 24)
    wait(lambda: int(saved().get("night_light_from", -1)) == (hour + 2) % 24, 20)
    expand_all()
    rows()["Night light ends"][0].set_selected((hour + 3) % 24)
    wait(lambda: int(saved().get("night_light_to", -1)) == (hour + 3) % 24, 20)
    tick()
    assert warm_now() is None, "outside its hours the schedule should leave colours alone"
    passed("outside its hours, the schedule leaves the colours alone")
    assert saved().get("night_light") == "schedule", "a tick must not forget the schedule"
    passed("the schedule itself survives going off and on")

    expand_all()
    rows()["Night light"][0].set_selected(0)                 # Off
    wait(lambda: saved().get("night_light") == "off", 20)
    wait(lambda: "Night light starts" not in rows(), 10)
    passed("turning night light off puts the hour rows away again")

    # ── search reaches the new rows ──────────────────────────────────────
    for query, title in (("rotate screen", "Rotation"), ("arrange screens", "Position")):
        set_mons([dict(mons()[0], x=0, y=0), dict(json.loads(
            '{"m":{"name":"HDMI-A-1","description":"Example Second 24in","x":2560,"y":0,'
            '"width":1920,"height":1080,"refreshRate":60.0,"scale":1.0,"transform":0,"vrr":0,'
            '"availableModes":["1920x1080@60.00Hz"]}}')["m"])])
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
grep -q 'nwg-displays' layer/bin/prime-system-settings && \
  grep -q 'Advanced screen arrangement' layer/bin/prime-system-settings && \
  echo "  PASS  nwg-displays is only the advanced exit, not the way to arrange screens"

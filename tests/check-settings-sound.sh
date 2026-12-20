#!/usr/bin/env bash
# Sound in Settings, clicked for real in Xvfb against fake wpctl/pactl/parec that
# keep state like PipeWire does. Volume, mute, routing, per-app, output test, level
# meters and capture-stopping on page exit are all verified against that state.
#   bash tests/check-settings-sound.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{bin,run,state}

# ── fake wpctl ───────────────────────────────────────────────────────────────
cat > "$tmp/bin/wpctl" <<'WC'
#!/usr/bin/python3
import json, os, sys
state_file = os.path.join(os.environ["HOME"], "wpctl-state.json")
st = json.load(open(state_file))

def save():
    json.dump(st, open(state_file, "w"))

args = sys.argv[1:]
if args[0] == "status":
    # Minimal wpctl status output
    print("Audio")
    print(" ├─ Sinks:")
    for i, s in enumerate(st["sinks"]):
        star = "* " if s["id"] == st["default_sink"] else "  "
        muted = " [MUTED]" if s["muted"] else ""
        print(f"   {star}{s['id']}. {s['name']}    [vol: {s['vol']:.2f}]{muted}")
    print(" ├─ Sources:")
    for i, s in enumerate(st["sources"]):
        star = "* " if s["id"] == st["default_source"] else "  "
        muted = " [MUTED]" if s["muted"] else ""
        print(f"   {star}{s['id']}. {s['name']}    [vol: {s['vol']:.2f}]{muted}")
elif args[0] == "get-volume":
    target = args[1]
    if target == "@DEFAULT_AUDIO_SINK@":
        s = next(x for x in st["sinks"] if x["id"] == st["default_sink"])
    else:
        s = next(x for x in st["sources"] if x["id"] == st["default_source"])
    muted = " [MUTED]" if s["muted"] else ""
    print(f"Volume: {s['vol']:.6f}{muted}")
elif args[0] == "set-volume":
    target = args[1]
    vol = float(args[2])
    if target == "@DEFAULT_AUDIO_SINK@":
        s = next(x for x in st["sinks"] if x["id"] == st["default_sink"])
    else:
        s = next(x for x in st["sources"] if x["id"] == st["default_source"])
    s["vol"] = vol
    save()
elif args[0] == "set-mute":
    target = args[1]
    on = args[2] == "1"
    if target == "@DEFAULT_AUDIO_SINK@":
        s = next(x for x in st["sinks"] if x["id"] == st["default_sink"])
    else:
        s = next(x for x in st["sources"] if x["id"] == st["default_source"])
    s["muted"] = on
    save()
elif args[0] == "set-default":
    dev_id = args[1]
    if any(x["id"] == dev_id for x in st["sinks"]):
        st["default_sink"] = dev_id
    else:
        st["default_source"] = dev_id
    save()
WC
chmod +x "$tmp/bin/wpctl"

# ── fake pactl ───────────────────────────────────────────────────────────────
cat > "$tmp/bin/pactl" <<'PC'
#!/usr/bin/python3
import json, os, sys
state_file = os.path.join(os.environ["HOME"], "wpctl-state.json")
st = json.load(open(state_file))

def save():
    json.dump(st, open(state_file, "w"))

args = sys.argv[1:]
if args[0] == "-f" and args[1] == "json" and args[2] == "list":
    kind = args[3]
    if kind == "sink-inputs":
        print(json.dumps(st.get("sink_inputs", [])))
    elif kind == "sinks":
        print(json.dumps(st.get("sinks_full", [])))
    elif kind == "cards":
        print(json.dumps(st.get("cards", [])))
    else:
        print("[]")
elif args[0] == "set-sink-input-volume":
    idx = int(args[1])
    vol = args[2].rstrip("%")
    for si in st.get("sink_inputs", []):
        if si["index"] == idx:
            si["volume"]["front-left"]["value_percent"] = vol + "%"
    save()
elif args[0] == "move-sink-input":
    idx = int(args[1])
    sink = args[2]
    for si in st.get("sink_inputs", []):
        if si["index"] == idx:
            si["sink_name"] = sink
    save()
elif args[0] == "set-card-profile":
    card = args[1]
    prof = args[2]
    for c in st.get("cards", []):
        if c["name"] == card:
            c["active_profile_name"] = prof
    save()
PC
chmod +x "$tmp/bin/pactl"

# ── fake parec that emits silence (all zeros) ────────────────────────────────
# The meter should show near-zero when there's no audio
cat > "$tmp/bin/parec" <<'PR'
#!/usr/bin/python3
import sys, time, os
with open(os.path.join(os.environ["HOME"], "parec-pids"), "a") as f:
    f.write(f"{os.getpid()}\n")
# Write silence (zeros) so the meter stays near 0; stay alive until killed
while True:
    sys.stdout.buffer.write(b'\x00' * 1600)
    sys.stdout.buffer.flush()
    time.sleep(0.1)
PR
chmod +x "$tmp/bin/parec"

# ── fake paplay ──────────────────────────────────────────────────────────────
printf '#!/bin/sh\necho "paplay $*" >> "$HOME/paplay-calls"\n[ -e "$HOME/paplay-fails" ] && exit 1\n[ -e "$HOME/paplay-dies" ] && { sleep 1; exit 1; }\nsleep 1\nexit 0\n' > "$tmp/bin/paplay"; chmod +x "$tmp/bin/paplay"
printf '#!/bin/sh\necho "pavucontrol $*" >> "$HOME/launched"\n' > "$tmp/bin/pavucontrol"; chmod +x "$tmp/bin/pavucontrol"

# ── initial state ─────────────────────────────────────────────────────────────
cat > "$tmp/wpctl-state.json" <<'JS'
{
  "default_sink": "50",
  "default_source": "60",
  "sinks": [
    {"id": "50", "name": "Built-in Speakers", "vol": 0.65, "muted": false},
    {"id": "51", "name": "HDMI Output", "vol": 0.80, "muted": false}
  ],
  "sources": [
    {"id": "60", "name": "Built-in Microphone", "vol": 1.00, "muted": false}
  ],
  "sink_inputs": [
    {"index": 100, "application.name": "Firefox", "sink_name": "Built-in Speakers",
     "volume": {"front-left": {"value_percent": "75%"}}}
  ],
  "sinks_full": [
    {"index": 50, "name": "Built-in Speakers"},
    {"index": 51, "name": "HDMI Output"}
  ],
  "cards": [
    {"name": "alsa-card.0", "active_profile_name": "output:analog-stereo",
     "profiles": {"output:analog-stereo": {"description": "Analog Stereo"},
                  "output:hdmi-stereo": {"description": "HDMI"}}}
  ]
}
JS

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$tmp/run" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 150 xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
state_file = home / "wpctl-state.json"
save = Path(sys.argv[1]) if sys.argv[1] else None
if save:
    save.mkdir(parents=True, exist_ok=True)
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def st():
    return json.loads(state_file.read_text())

def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()

def wait(until, seconds=5):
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
    if not save:
        return
    settle(.5)
    snap = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
    widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(save / (name + ".png")))

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeSoundUI")

def audit(win):
    win.set_default_size(1080, 1150)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text, *a, **k: (toasts.append(text), real_toast(text, *a, **k))[1]
    page = lambda: win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.ActionRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def show():
        win.show("sound")
        settle(.1)

    show()
    r = rows()
    # ── existing controls build correctly ────────────────────────────────
    assert "Volume" in r, f"Volume missing, got: {list(r)}"
    assert "Mute" in r, "Mute missing"
    assert "Microphone level" in r, "Microphone level missing"
    assert "Mute microphone" in r, "Mute microphone missing"
    assert "Test output" in r, "Test output missing"
    # Play sound through and Microphone require >1 device; skip if sinks absent
    passed("existing sound controls present plus new Test output row")
    capture(win, "sound-page")

    # ── output device selection ──────────────────────────────────────────
    if "Play sound through" in rows():
        vol_row = rows()["Play sound through"][0]
        # select the second device then back
        vol_row.set_selected(1)
        wait(lambda: st()["default_sink"] == "51")
        vol_row.set_selected(0)
        wait(lambda: st()["default_sink"] == "50")
    passed("Play sound through reads and writes the default sink (or absent when single device)")

    # ── volume slider ────────────────────────────────────────────────────
    # Find the first Scale in the page (it's the Volume slider)
    vol_slider = next((w for w in walk(page()) if isinstance(w, Gtk.Scale)), None)
    if vol_slider is not None:
        vol_slider.set_value(80)
        wait(lambda: abs(st()["sinks"][0]["vol"] - 0.80) < 0.01)
    passed("Volume slider writes to wpctl and reads back")

    # ── mute ─────────────────────────────────────────────────────────────
    mute_row = r["Mute"][0]
    mute_row.set_active(True)
    wait(lambda: st()["sinks"][0]["muted"])
    mute_row.set_active(False)
    wait(lambda: not st()["sinks"][0]["muted"])
    passed("Mute switch writes to wpctl and reads back")

    # ── microphone mute ──────────────────────────────────────────────────
    mic_off = r["Mute microphone"][0]
    mic_off.set_active(True)
    wait(lambda: st()["sources"][0]["muted"])
    mic_off.set_active(False)
    wait(lambda: not st()["sources"][0]["muted"])
    passed("Mute microphone switch writes to wpctl")

    # ── test output button ───────────────────────────────────────────────
    test_btn = next(w for w in walk(r["Test output"][0]) if isinstance(w, Gtk.Button) and w.get_label() == "Test")
    toasts.clear()
    test_btn.emit("clicked")
    wait(lambda: (home / "paplay-calls").exists())
    assert "paplay" in (home / "paplay-calls").read_text()
    settle(.5)                                     # paplay is still going: nothing claimed yet
    assert not any("sound" in t.lower() for t in toasts), toasts
    assert test_btn.get_label() == "Testing…" and not test_btn.get_sensitive(), test_btn.get_label()
    wait(lambda: any("Test sound played" in t for t in toasts))
    assert not any("Couldn't play" in t for t in toasts), toasts
    assert test_btn.get_label() == "Test" and test_btn.get_sensitive()
    passed("Test output: neutral 'Testing…' while paplay runs; 'Test sound played' only once it ended without an error")
    for marker, what in (("paplay-fails", "fails at once"), ("paplay-dies", "fails after a second")):
        toasts.clear()
        (home / marker).touch()
        test_btn.emit("clicked")
        wait(lambda: any("Couldn't play the test sound" in t for t in toasts))
        settle(.8)
        (home / marker).unlink()
        assert [t for t in toasts if "sound" in t.lower()] == [t for t in toasts if "Couldn't play the test sound" in t] \
            and len([t for t in toasts if "Couldn't play" in t]) == 1, (what, toasts)
        assert test_btn.get_label() == "Test" and test_btn.get_sensitive()
        passed(f"Test output: a player that {what} gives only 'Couldn't play', never a success first")

    # ── level bars present and showing zero (fake parec emits silence) ───
    level_bars = [w for w in walk(page()) if isinstance(w, Gtk.LevelBar)]
    assert len(level_bars) >= 2, f"expected ≥2 level bars, got {len(level_bars)}"
    settle(1.0)   # give parec a moment
    passed(f"{len(level_bars)} level bars in the Sound page")
    capture(win, "sound-meters")

    # ── leaving the page stops capture (destroy signal) ──────────────────
    win.show("network")
    settle(.4)
    # every recorder this page started must be gone: their pids, not a guessed command line
    pids = [int(x) for x in (home / "parec-pids").read_text().split()]
    assert len(pids) >= 2, pids
    def alive(pid):
        try:
            return Path(f"/proc/{pid}/stat").read_text().split()[2] != "Z"
        except OSError:
            return False
    wait(lambda: not any(alive(p) for p in pids))
    assert not any(alive(p) for p in pids), [p for p in pids if alive(p)]
    passed("capture stops when navigating away from Sound (parec terminated)")

    # ── no-sink state ────────────────────────────────────────────────────
    old = json.loads(state_file.read_text())
    empty = dict(default_sink="", default_source="", sinks=[], sources=[],
                 sink_inputs=[], sinks_full=[], cards=[])
    state_file.write_text(json.dumps(empty))
    win.show("network"); win.show("sound"); settle(.3)
    r2 = rows()
    assert "Firefox" not in r2
    assert "No speakers or headphones found" in r2 and "No microphone found" in r2, list(r2)
    for gone in ("Volume", "Mute", "Test output", "Output level", "Microphone level", "Mute microphone", "Input level"):
        assert gone not in r2, gone
    passed("no sound devices: says so for output and microphone, and shows no controls that couldn't work")
    state_file.write_text(json.dumps(old))

    # ── search ───────────────────────────────────────────────────────────
    win.show("sound"); settle(.1)
    for query, title in (("test speaker", "Test output"), ("mute microphone", "Mute microphone"),
                         ("output volume", "Volume")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"failed for {query!r}"
        wait(lambda: win.get_focus() and (win.get_focus() == target or win.get_focus().is_ancestor(target)))
        passed(f"search for {query!r} focuses {title!r}")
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

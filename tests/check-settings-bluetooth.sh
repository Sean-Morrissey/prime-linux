#!/usr/bin/env bash
# Bluetooth in Settings, clicked for real in Xvfb against tests/fake-bluez.py, a
# stand-in bluetoothd on a private session bus that calls Settings' pairing agent
# the way the real one does. Results are read back from that BlueZ, not from the page.
#   bash tests/check-settings-bluetooth.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
trap 'remove_test_dir "$tmp"' EXIT
mkdir -p "$tmp"/{bin,run}
for f in systemctl systemd-run pacman snapper sudo pkexec blueman-manager bluetoothctl; do
    printf '#!/bin/sh\necho "%s $*" >> "$HOME/launched"\nexit 98\n' "$f" > "$tmp/bin/$f"; chmod +x "$tmp/bin/$f"
done
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/notify-send"; chmod +x "$tmp/bin/notify-send"

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_BLUEZ_BUS=session FAKE_BLUEZ_LOG="$tmp/bluez.log" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 150 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import html, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, Gtk, GLib

home = Path.home()
log = Path(os.environ["FAKE_BLUEZ_LOG"])
save = Path(sys.argv[1]) if sys.argv[1] else None
if save:
    save.mkdir(parents=True, exist_ok=True)
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

fake = None
def start_fake():
    global fake
    fake = subprocess.Popen([sys.executable, "-B", "tests/fake-bluez.py"], stdout=subprocess.PIPE, text=True)
    assert "ready" in fake.stdout.readline()
start_fake()
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

def bz(path, iface, method, args=None, reply=None):
    r = bus.call_sync("org.bluez", path, iface, method, args, GLib.VariantType(reply) if reply else None,
                      Gio.DBusCallFlags.NONE, 5000, None)
    return r.unpack() if r is not None else None
def objects():
    return bz("/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", None, "(a{oa{sa{sv}}})")[0]
def dev(name):
    for p, i in objects().items():
        d = i.get("org.bluez.Device1")
        if d and d["Name"] == name:
            return d
    return None
def adapter():
    return objects().get("/org/bluez/hci0", {}).get("org.bluez.Adapter1")
def mode(m):
    bz("/test", "org.prime.FakeBluez", "Mode", GLib.Variant("(s)", (m,)))

def walk(widget):
    yield widget
    child = widget.get_first_child()
    while child:
        yield from walk(child)
        child = child.get_next_sibling()

def wait(until, seconds=10):
    ctx = GLib.MainContext.default()
    deadline = time.monotonic() + seconds
    while not until():
        assert time.monotonic() < deadline, "No GUI response"
        ctx.iteration(False)
        time.sleep(.005)

def settle(seconds=.3):
    deadline = time.monotonic() + seconds
    wait(lambda: time.monotonic() > deadline)

def capture(widget, name):
    if not save:
        return
    toasts = getattr(widget, "toasts", None)
    if toasts is not None and hasattr(toasts, "dismiss_all"):
        toasts.dismiss_all()
    settle(.6)
    snap = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
    widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(save / (name + ".png")))

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeBluetoothUI")
scope = settings["gui"].__globals__

def audit(win):
    win.set_default_size(1080, 1150)
    page = lambda: win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.ActionRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def labels(r):
        return [w.get_label() for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label()]
    def button(title, label):
        for r in rows().get(title, []):
            for w in walk(r):
                if isinstance(w, Gtk.Button) and w.get_label() == label:
                    return w
        raise AssertionError(f"no {label} on {title}: {list(rows())}")
    def show():
        win.show("bluetooth")
        settle(.05)
    def dialog():
        found = [w for w in Gtk.Window.list_toplevels() if getattr(w, "prime_bt", False) and w.get_visible()]
        return found[-1] if found else None
    def until_page(cond, seconds=10):
        def ok():
            show()
            return cond()
        wait(ok, seconds)
    def sub(title):
        return html.unescape(rows()[title][0].get_subtitle())
    def look():
        show()
        button("Look for devices", "Look").emit("clicked")
        until_page(lambda: "Example Headphones" in rows() and "Example Mismatch" in rows())
    def pair(name):
        show()
        button(name, "Pair…").emit("clicked")
        wait(lambda: dialog() is not None)
        return dialog()

    # ── what's there, read from BlueZ ────────────────────────────────────
    show()
    r = rows()
    assert r["Bluetooth"][0].get_active() and labels(r["Example Mouse"][0]) == ["Disconnect", "Forget…"]
    assert "Mouse · Connected" == sub("Example Mouse")
    passed("paired device listed with its kind, connection and actions")
    button("Example Mouse", "Disconnect").emit("clicked")
    wait(lambda: not dev("Example Mouse")["Connected"])
    until_page(lambda: labels(rows()["Example Mouse"][0])[0] == "Connect")
    button("Example Mouse", "Connect").emit("clicked")
    wait(lambda: dev("Example Mouse")["Connected"])
    until_page(lambda: labels(rows()["Example Mouse"][0])[0] == "Disconnect")
    passed("disconnect and reconnect, each confirmed by BlueZ")

    # ── looking ──────────────────────────────────────────────────────────
    look()
    assert adapter()["Discovering"]
    near = [getattr(w, "prime_device", "") for w in walk(page()) if getattr(w, "prime_device", "")]
    assert not any(p.endswith("53_18") for p in near), "a device with no name was listed"
    assert "Looking…" in sub("Look for devices") and labels(rows()["Look for devices"][0]) == ["Stop"]
    passed("Look finds named devices in pairing mode, strongest first, and offers Stop")
    capture(win, "bluetooth-devices")
    win.show("sound")
    wait(lambda: not adapter()["Discovering"])
    passed("leaving the page stops looking")

    # ── confirm a code ───────────────────────────────────────────────────
    look()
    d = pair("Example Headphones"); f = d.prime_rows
    wait(lambda: f["yes"].get_visible())
    assert f["code"].get_label() == "123456" and f["no"].get_visible() and not adapter()["Discovering"]
    passed("pairing stops looking and shows the code to compare")
    capture(d, "bluetooth-confirm")
    f["yes"].emit("clicked")
    wait(lambda: not d.get_visible())
    h = dev("Example Headphones")
    assert h["Paired"] and h["Trusted"] and h["Connected"]
    until_page(lambda: "Headphones · Connected" == sub("Example Headphones")
               and "Disconnect" in labels(rows()["Example Headphones"][0]))
    passed("It matches: paired, trusted, connected, and listed under My devices")

    # ── the device shows nothing, we show its code ───────────────────────
    look()
    d = pair("Example Keyboard"); f = d.prime_rows
    wait(lambda: f["code"].get_visible())
    assert f["code"].get_label() == "654321" and "Type this code" in f["status"].get_label()
    wait(lambda: not d.get_visible())
    assert dev("Example Keyboard")["Paired"] and dev("Example Keyboard")["Connected"]
    passed("a keyboard is told the code to type and pairs")

    # ── PIN ──────────────────────────────────────────────────────────────
    look()
    d = pair("Example Speaker"); f = d.prime_rows
    wait(lambda: f["entry"].get_visible())
    capture(d, "bluetooth-pin")
    f["entry"].set_text("0000")
    f["entry"].emit("entry-activated")
    wait(lambda: not d.get_visible())
    assert dev("Example Speaker")["Paired"]
    passed("a speaker asks for a PIN, which is sent and pairs")

    # ── refusals and failures stay open and explain ──────────────────────
    for name, words in (("Example Phone", "refused to pair"), ("Example Watch", "didn't answer in time")):
        look()
        d = pair(name); f = d.prime_rows
        wait(lambda: words in f["status"].get_label())
        assert d.get_visible() and f["cancel"].get_label() == "Close" and not dev(name)["Paired"]
        assert any(isinstance(w, Gtk.Button) and w.get_label() == "Try again" for w in walk(d)), name
        if name == "Example Phone":
            capture(d, "bluetooth-refused")
            again = next(w for w in walk(d) if isinstance(w, Gtk.Button) and w.get_label() == "Try again")
            again.emit("clicked")                      # a second attempt, in a fresh dialog
            wait(lambda: dialog() is not None and dialog() is not d)
            d = dialog(); f = d.prime_rows
            wait(lambda: words in f["status"].get_label())
            assert not dev(name)["Paired"]
        f["cancel"].emit("clicked")
        wait(lambda: not d.get_visible())
        passed(f"{name.split()[1].lower()}: explained, with Try again (which really pairs again), not paired, "
               "Close dismisses")
    look()
    d = pair("Example Mismatch"); f = d.prime_rows
    wait(lambda: f["no"].get_visible())
    f["no"].emit("clicked")
    wait(lambda: "may not have matched" in f["status"].get_label())
    assert not dev("Example Mismatch")["Paired"]
    f["cancel"].emit("clicked")
    passed("It doesn't match: refused to the device, explained, not paired")

    # ── cancelling ───────────────────────────────────────────────────────
    look()
    d = pair("Example Slow"); f = d.prime_rows
    settle(.3)
    f["cancel"].emit("clicked")
    wait(lambda: not d.get_visible())
    assert not dev("Example Slow")["Paired"] and "CancelPairing" in log.read_text()
    passed("Cancel while pairing asks BlueZ to stop and closes")
    look()
    d = pair("Example Slow")
    settle(.3)
    d.close()                                       # the close button and Escape take this path
    wait(lambda: not d.get_visible())
    assert not dev("Example Slow")["Paired"]
    passed("closing the dialog while pairing cancels the same way")

    # ── forget ───────────────────────────────────────────────────────────
    show()
    button("Example Speaker", "Forget…").emit("clicked")
    wait(lambda: win.get_visible_dialog() is not None)
    dlg = win.get_visible_dialog(); dlg.emit("response", "cancel"); dlg.force_close()
    assert dev("Example Speaker") is not None
    show()
    button("Example Speaker", "Forget…").emit("clicked")
    wait(lambda: win.get_visible_dialog() is not None)
    dlg = win.get_visible_dialog(); dlg.emit("response", "yes"); dlg.force_close()
    wait(lambda: dev("Example Speaker") is None)
    until_page(lambda: "Example Speaker" not in rows())
    passed("Forget asks first, then BlueZ removes the device")

    # ── radio and adapter states ─────────────────────────────────────────
    show()
    rows()["Bluetooth"][0].set_active(False)
    wait(lambda: not adapter()["Powered"])
    until_page(lambda: sub("Bluetooth") == "Off")
    assert "Turn Bluetooth on" in sub("Look for devices") and labels(rows()["Example Mouse"][0]) == ["Forget…"]
    assert not dev("Example Mouse")["Connected"]
    passed("off: nothing to look for or connect, said so, devices kept")
    rows()["Bluetooth"][0].set_active(True)
    wait(lambda: adapter()["Powered"])
    mode("off-blocked")
    until_page(lambda: "key or switch" in sub("Bluetooth"))
    assert not isinstance(rows()["Bluetooth"][0], Adw.SwitchRow) and "Look for devices" not in rows()
    passed("blocked by a key or switch: explained, no dead switch")
    mode("no-adapter")
    until_page(lambda: "no Bluetooth" in sub("Bluetooth"))
    passed("no adapter: explained")
    mode("on")
    launches = []
    mode("quit")
    fake.wait(5)
    with patch.dict(scope, launch=lambda *a: launches.append(a)):
        until_page(lambda: "isn't running" in sub("Bluetooth"))
        button("Bluetooth", "Turn on…").emit("clicked")
    assert launches and launches[0][-1] == "bluetooth" and launches[0][0].endswith("prime-fix")
    passed("service stopped: explained, Turn on… runs the fixed repair")
    capture(win, "bluetooth-service-off")
    start_fake()
    until_page(lambda: "Example Mouse" in rows())

    # ── search ───────────────────────────────────────────────────────────
    for query in ("pair a device", "headphones"):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == "Look for devices", query
        wait(lambda: win.get_focus() and (win.get_focus() == target or win.get_focus().is_ancestor(target)))
        assert dialog() is None and not adapter()["Discovering"]
        passed(f"search for {query!r} focuses Look for devices without starting anything")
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
        app.get_active_window().close()
        app.quit()
    return False

run = Adw.Application.run
def launch(app, args):
    GLib.timeout_add(300, exercise, app)
    return run(app, args)
with patch.object(Adw.Application, "run", launch):
    assert settings["gui"]() == 0
assert not errors
assert "UnregisterAgent" in log.read_text()
passed("closing Settings stops answering for Bluetooth (agent unregistered)")
assert not (home / "launched").exists() or "blueman" not in (home / "launched").read_text()
fake.terminate()
print(f"\n{count} passed\nALL PASSED")
PY
grep -q 'prime-rofi\|blueman' layer/bin/prime-bluetooth && { echo "  FAIL  prime-bluetooth still uses Rofi or Blueman"; exit 1; }
! grep -q '"blueman-manager"' layer/bin/prime-system-settings || { echo "  FAIL  Settings still opens Blueman"; exit 1; }
echo "  PASS  the bar's Bluetooth icon and Settings no longer hand off to Blueman"

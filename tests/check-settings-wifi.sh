#!/usr/bin/env bash
# Wi-Fi & Network in Settings, clicked for real in Xvfb against a fake
# NetworkManager that keeps state the way the real one does (a failed first
# join leaves a saved profile behind; joining swaps the active network). Every
# result is read back from that state, never from what the page last showed.
# Network names are made up. Passwords must never appear on a command line.
#   bash tests/check-settings-wifi.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{bin,run}
cat > "$tmp/bin/nmcli" <<'NM'
#!/usr/bin/python3
"""Just enough NetworkManager for Settings. State lives in $HOME/nm.json."""
import json, os, sys, time, uuid
path = os.path.join(os.environ["HOME"], "nm.json")
st = json.load(open(path))
argv = sys.argv[1:]
with open(os.path.join(os.environ["HOME"], "nm-calls"), "a") as log:
    log.write(" ".join(argv) + "\n")
def save():
    tmp = f"{path}.{os.getpid()}"                  # replace in one step: the test may be reading it
    with open(tmp, "w") as f:
        json.dump(st, f)
    os.replace(tmp, path)
def esc(v):
    return v.replace("\\", "\\\\").replace(":", "\\:")
def conn(name=None, uid=None):
    return next((c for c in st["conns"] if (name and c["name"] == name) or (uid and c["uuid"] == uid)), None)
ask = "--ask" in argv
args = [a for a in argv if a != "--ask"]
if args[:1] == ["--wait"]:
    args = args[2:]
if args[:2] == ["-t", "-f"]:
    fields, args = args[2], args[3:]
elif args[:1] == ["-g"]:
    fields, args = args[1], args[2:]
else:
    fields = ""
dev = st["device"]
def activate(c, password):
    ap = next((a for a in st["aps"] + st["hidden"] if a["ssid"] == c["ssid"]), None)
    if st.get("slow"):
        time.sleep(30)
    if ap is None:
        print(f"Error: No network with SSID '{c['ssid']}' found."); sys.exit(10)
    if ap.get("psk"):
        if password is not None:
            c["psk"] = password
        if c.get("psk") != ap["psk"]:
            save()
            print("Error: Connection activation failed: Secrets were required, but not provided."); sys.exit(4)
    st["active"] = c["name"]; save()
    print(f"Device '{dev}' successfully activated with '{c['uuid']}'.")
def read_password():
    if "passwd-file" in args:                       # 802-11-wireless-security.psk:<password> on stdin
        line = sys.stdin.readline().rstrip("\n")
        return line.split(":", 1)[1] if ":" in line else ""
    if not ask:
        return None
    sys.stdout.write("Password: "); sys.stdout.flush()
    return sys.stdin.readline().rstrip("\n")

if args == ["device"]:
    for d in ([dev] if dev else []):
        state = "connected" if st["active"] else ("disconnected" if st["radio"] == "enabled" else "unavailable")
        print(f"{d}:wifi:{state}:{esc(st['active'] or '')}")
    print("eth0:ethernet:connected:Wired connection 1")
elif args == ["radio"]:
    print(f"{st['hw'] if dev else 'missing'}:{st['radio']}" if fields == "WIFI-HW,WIFI" else st["radio"])
elif args[:2] == ["radio", "wifi"]:
    st["radio"] = "enabled" if args[2] == "on" else "disabled"
    if args[2] == "off":
        st["active"] = None
    save()
elif args[:3] == ["connection", "show", "id"]:
    c = conn(args[3]); print(c["ssid"] if c else ""); sys.exit(0 if c else 10)
elif args == ["connection", "show"] and fields == "UUID,TYPE" and st.get("blind"):
    st["blind"] -= 1; save()                       # NetworkManager didn't answer this once
elif args == ["connection", "show"]:
    for c in st["conns"]:
        t = c.get("type", "802-11-wireless")
        print(f"{c['uuid']}:{t}" if fields == "UUID,TYPE" else f"{esc(c['name'])}:{t}:{'yes' if st['active'] == c['name'] or c.get('up') else 'no'}")
    if fields != "UUID,TYPE":
        print("Wired connection 1:802-3-ethernet:yes")
elif args[:3] == ["device", "wifi", "list"]:
    if st["radio"] == "enabled" and dev:
        for a in st["aps"]:
            on = st["active"] and conn(st["active"])["ssid"] == a["ssid"]
            print(f"{'*' if on else ' '}:{a['signal']}:{a.get('security', 'WPA2' if a.get('psk') else '')}:{esc(a['ssid'])}")
        print(" :30:WPA2:")                         # a hidden network: no name
elif args[:3] == ["device", "wifi", "connect"]:
    ssid = args[3]
    pw = read_password()
    c = conn(ssid) or {"name": ssid, "ssid": ssid, "uuid": str(uuid.uuid4())}
    if c not in st["conns"]:
        st["conns"].append(c); save()
    activate(c, pw)
elif args[:2] == ["connection", "add"]:
    kv = dict(zip(args[2::2], args[3::2]))
    new = str(uuid.uuid4())
    st["conns"].append({"name": kv["con-name"], "ssid": kv["ssid"], "uuid": new,
                        "hidden": kv.get("802-11-wireless.hidden") == "yes", "autoconnect": kv.get("connection.autoconnect")})
    save()
    print(f"Connection '{kv['con-name']}' ({new}) successfully added.")
elif args[:3] == ["connection", "modify", "id"]:
    c = conn(args[3])
    if c is None:
        sys.exit(10)
    c["autoconnect"] = args[5]; save()
elif args[:2] == ["device", "monitor"]:
    time.sleep(600)                                 # Settings stops it when the join is over
elif args[:3] == ["device", "wifi", "rescan"]:
    pass
elif args[:3] == ["connection", "up", "id"]:
    c = conn(args[3])
    if c is None:
        print(f"Error: unknown connection '{args[3]}'."); sys.exit(10)
    if c.get("type") == "vpn":
        c["up"] = True; save(); sys.exit(0)
    activate(c, read_password())
elif args[:3] == ["connection", "down", "id"]:
    c = conn(args[3])
    if c and c.get("type") == "vpn":
        c["up"] = False
    elif st["active"] == args[3]:
        st["active"] = None
    else:
        print("Error: not an active connection"); sys.exit(10)
    save()
elif args[:2] == ["connection", "delete"]:
    c = conn(args[3]) if args[2] == "id" else conn(uid=args[3])
    if c is None:
        sys.exit(10)
    st["conns"].remove(c)
    if st["active"] == c["name"]:
        st["active"] = None
    save()
elif args[:3] == ["device", "wifi", "hotspot"]:
    if st["radio"] != "enabled":
        print("Error: Wi-Fi is disabled"); sys.exit(1)
    if not conn("Hotspot"):
        st["conns"].append({"name": "Hotspot", "ssid": "Hotspot-test", "uuid": str(uuid.uuid4())})
    st["active"] = "Hotspot"; save()
elif args[:3] == ["device", "wifi", "show-password"]:
    print("SSID: Hotspot-test\nSecurity: WPA\nPassword: fixture-hotspot")
elif args[:2] == ["connection", "import"]:
    st["conns"].append({"name": "Example VPN", "type": "vpn", "uuid": str(uuid.uuid4())}); save()
else:
    print("fake nmcli: unhandled " + " ".join(argv), file=sys.stderr); sys.exit(2)
NM
chmod +x "$tmp/bin/nmcli"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/notify-send"; chmod +x "$tmp/bin/notify-send"
printf '#!/bin/sh\necho "eth0 UP 192.0.2.10/24"\n' > "$tmp/bin/ip"; chmod +x "$tmp/bin/ip"   # documentation address, never this machine's
for f in systemctl systemd-run pacman snapper sudo pkexec nm-connection-editor tailscale; do
    printf '#!/bin/sh\necho "%s $*" >> "$HOME/launched"\nexit 98\n' "$f" > "$tmp/bin/$f"; chmod +x "$tmp/bin/$f"
done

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
nm = home / "nm.json"
save = Path(sys.argv[1]) if sys.argv[1] else None
if save:
    save.mkdir(parents=True, exist_ok=True)
SECRET = "correct-horse-7"
WRONG = "wrong-guess-99"
HIDDEN_SECRET = "hidden-pass-42"
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def reset(**kw):
    state = dict(device="wlan0", hw="enabled", radio="enabled", active="Example Home", slow=False,
                 conns=[{"name": "Example Home", "ssid": "Example Home", "uuid": "u-home", "psk": "home-pass-1"},
                        {"name": "Example Library", "ssid": "Example Library", "uuid": "u-lib", "psk": "old-pass-1"}],
                 aps=[{"ssid": "Example Home", "signal": 82, "psk": "home-pass-1"},
                      {"ssid": "Example Cafe", "signal": 55, "psk": SECRET},
                      {"ssid": "Example Open", "signal": 40},
                      {"ssid": "Example Work", "signal": 35, "security": "WPA2 802.1X"},
                      {"ssid": "Example Library", "signal": 60, "psk": "new-pass-1"},
                      {"ssid": "Example: Colon", "signal": 20, "psk": "colon-pass-1"}],
                 hidden=[{"ssid": "Example Hidden", "psk": HIDDEN_SECRET}])
    state.update(kw)
    write(state)

def write(state):
    tmp = nm.with_suffix(".tmp")
    tmp.write_text(json.dumps(state))
    tmp.replace(nm)

def nmstate():
    return json.loads(nm.read_text())

def walk(widget):
    yield widget
    child = widget.get_first_child()
    while child:
        yield from walk(child)
        child = child.get_next_sibling()

def focused_row_title(win):
    """The title of the settings row holding keyboard focus (focus may sit on a switch inside it)."""
    w = win.get_focus()
    while w is not None and not isinstance(w, Adw.PreferencesRow):
        w = w.get_parent()
    return html.unescape(w.get_title()) if w is not None else None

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

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeWifiUI")
scope = settings["gui"].__globals__

def audit(win):
    win.set_default_size(1080, 1150)
    def page():
        return win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.ActionRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def row(title, n=0):
        return rows()[title][n]
    def button(r, label):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label() == label)
    def labels(r):
        return [w.get_label() for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label()]
    def show():
        win.show("network")
        settle(.05)
    def dialog():
        found = [w for w in Gtk.Window.list_toplevels() if getattr(w, "prime_wifi", False) and w.get_visible()]
        return found[-1] if found else None
    def until_refreshed(cond, seconds=10):
        def ok():
            show()
            return cond()
        wait(ok, seconds)

    # ── what's around, read live ─────────────────────────────────────────
    reset()
    show()
    r = rows()
    assert r["Wi-Fi"][0].get_active() and "Example Home" in html.unescape(r["Wi-Fi"][0].get_subtitle())
    names = [getattr(w, "prime_network", None) for w in walk(page()) if getattr(w, "prime_network", None)]
    assert names[0] == "Example Home" and "Example Cafe" in names and "Example: Colon" in names, names
    assert "" not in names and len(names) == len(set(names))
    passed("scan lists named networks once each, connected first, hidden and escaped names handled")
    assert labels(r["Example Home"][0]) == ["Disconnect"] and labels(r["Example Cafe"][0]) == ["Join…"]
    assert labels(r["Example Library"][0]) == ["Connect"]
    assert "work or school" in html.unescape(r["Example Work"][0].get_subtitle()) and labels(r["Example Work"][0]) == ["Set up…"]
    assert "Choose a network" in r and "Look again" in labels(r["Choose a network"][0])
    passed("each network offers the right action (disconnect, join, connect, enterprise setup)")
    capture(win, "wifi-networks")
    button(row("Choose a network"), "Look again").emit("clicked")
    wait(lambda: "--rescan yes" in (home / "nm-calls").read_text())
    passed("Look again asks NetworkManager for a fresh scan")

    # ── join secured: wrong password, retry, then really connected ───────
    button(row("Example Cafe"), "Join…").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog(); f = d.prime_rows
    f["join"].emit("clicked")
    assert "password first" in f["status"].get_label() and d.get_visible()
    f["password"].set_text("short")
    f["join"].emit("clicked")
    assert "8 to 63" in f["status"].get_label()
    passed("empty and too-short passwords are caught before trying")
    f["password"].set_text(WRONG)
    f["join"].emit("clicked")
    wait(lambda: "didn't accept" in f["status"].get_label())
    assert d.get_visible() and f["password"].get_text() == "" and f["join"].get_sensitive()
    s = nmstate()
    assert s["active"] == "Example Home" and "Example Cafe" not in {c["name"] for c in s["conns"]}
    passed("wrong password: dialog stays open, no half-saved network, previous network still connected")
    capture(d, "wifi-wrong-password")
    s = nmstate(); s["blind"] = 1; write(s)       # the list of saved networks fails once, then comes back
    f["password"].set_text(WRONG)
    f["join"].emit("clicked")
    wait(lambda: "didn't accept" in f["status"].get_label() and f["join"].get_sensitive())
    s = nmstate(); names = {c["name"] for c in s["conns"]}
    assert {"Example Home", "Example Library"} <= names and "Example Cafe" not in names, names
    passed("a failed join removes only the profile it made, even when NetworkManager was slow to answer")
    f["password"].set_text(SECRET)
    f["password"].emit("entry-activated")
    wait(lambda: not d.get_visible())
    s = nmstate()
    assert s["active"] == "Example Cafe" and any(c["name"] == "Example Cafe" for c in s["conns"])
    until_refreshed(lambda: "Example Cafe" in html.unescape(row("Wi-Fi").get_subtitle()))
    assert labels(row("Example Cafe")) == ["Disconnect"]
    passed("retry with the right password joins and the page shows the live connection")

    # ── disconnect, reconnect, password changed on a saved network ───────
    button(row("Example Cafe"), "Disconnect").emit("clicked")
    wait(lambda: nmstate()["active"] is None)
    until_refreshed(lambda: "Example Cafe" in rows() and labels(row("Example Cafe")) == ["Connect"])
    passed("disconnect leaves Wi-Fi on and the network saved")
    button(row("Example Cafe"), "Connect").emit("clicked")
    wait(lambda: nmstate()["active"] == "Example Cafe")
    passed("reconnect to a saved network without retyping the password")
    button(row("Example Library"), "Connect").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog(); f = d.prime_rows
    assert "changed" in f["status"].get_label()
    f["password"].set_text("new-pass-1")
    f["join"].emit("clicked")
    wait(lambda: not d.get_visible())
    assert nmstate()["active"] == "Example Library"
    passed("a saved network whose password changed asks for the new one, then connects")

    # ── open network ─────────────────────────────────────────────────────
    show()
    button(row("Example Open"), "Join…").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog()
    assert d.prime_rows["password"] is None
    d.prime_rows["join"].emit("clicked")
    wait(lambda: not d.get_visible())
    assert nmstate()["active"] == "Example Open"
    passed("an open network warns, needs no password and joins")

    # ── hidden network ───────────────────────────────────────────────────
    show()
    button(row("Join a hidden network"), "Join…").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog(); f = d.prime_rows
    f["join"].emit("clicked")
    assert "name first" in f["status"].get_label()
    f["name"].set_text("Example Nowhere")
    f["password"].set_text(HIDDEN_SECRET)
    f["join"].emit("clicked")
    wait(lambda: "Can't find" in f["status"].get_label())
    assert "Example Nowhere" not in {c["name"] for c in nmstate()["conns"]}
    passed("a hidden name that isn't there says so and saves nothing")
    f["name"].set_text("Example Hidden")
    f["password"].set_text(HIDDEN_SECRET)
    f["join"].emit("clicked")
    wait(lambda: not d.get_visible())
    calls = (home / "nm-calls").read_text()
    hidden = next(c for c in nmstate()["conns"] if c["name"] == "Example Hidden")
    assert nmstate()["active"] == "Example Hidden" and hidden["hidden"] and hidden["autoconnect"] == "yes"
    assert calls.count("connection up id Example Nowhere") == 2   # a hidden name gets one more try before "can't find"
    passed("hidden network joins with its exact name")

    # ── cancelling ───────────────────────────────────────────────────────
    reset()
    show()
    button(row("Example Cafe"), "Join…").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog()
    d.prime_rows["cancel"].emit("clicked")
    wait(lambda: not d.get_visible())
    assert nmstate()["active"] == "Example Home"
    passed("Cancel before joining closes and changes nothing")
    s = nmstate(); s["slow"] = True; write(s)
    button(row("Example Cafe"), "Join…").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog(); f = d.prime_rows
    f["password"].set_text(SECRET)
    f["join"].emit("clicked")
    wait(lambda: any(c["name"] == "Example Cafe" for c in nmstate()["conns"]))
    f["cancel"].emit("clicked")
    wait(lambda: not d.get_visible(), 20)
    s = nmstate()
    assert "Example Cafe" not in {c["name"] for c in s["conns"]} and s["active"] == "Example Home", s
    passed("Cancel during a join stops it, removes the half-made network and keeps the old one")
    button(row("Example Cafe"), "Join…").emit("clicked")
    wait(lambda: dialog() is not None)
    d = dialog(); f = d.prime_rows
    f["password"].set_text(SECRET)
    f["join"].emit("clicked")
    wait(lambda: any(c["name"] == "Example Cafe" for c in nmstate()["conns"]))
    d.close()                                       # the window's close button and Escape take this path
    wait(lambda: not d.get_visible(), 20)
    assert "Example Cafe" not in {c["name"] for c in nmstate()["conns"]}
    passed("closing the dialog mid-join cancels the same way")
    s = nmstate(); s["slow"] = False; write(s)

    # ── forget, with confirmation ────────────────────────────────────────
    show()
    gs = [w for w in rows()["Example Library"] if "Forget…" in labels(w)][0]
    button(gs, "Forget…").emit("clicked")
    wait(lambda: win.get_visible_dialog() is not None)
    win.get_visible_dialog().emit("response", "cancel")
    win.get_visible_dialog() and win.get_visible_dialog().force_close()
    assert any(c["name"] == "Example Library" for c in nmstate()["conns"])
    passed("declining Forget keeps the network")
    show()
    gs = [w for w in rows()["Example Library"] if "Forget…" in labels(w)][0]
    button(gs, "Forget…").emit("clicked")
    wait(lambda: win.get_visible_dialog() is not None)
    dlg = win.get_visible_dialog(); dlg.emit("response", "yes"); dlg.force_close()
    wait(lambda: not any(c["name"] == "Example Library" for c in nmstate()["conns"]))
    until_refreshed(lambda: not any("Forget…" in labels(w) for w in rows().get("Example Library", [])))
    passed("Forget removes the saved network after confirmation")

    # ── hotspot and VPN, read back ───────────────────────────────────────
    show()
    row("Hotspot").set_active(True)
    wait(lambda: nmstate()["active"] == "Hotspot")
    until_refreshed(lambda: "Join it with" in rows())
    assert "Turn the hotspot off" in html.unescape(row("Choose a network").get_subtitle())
    passed("hotspot turns on, shows how to join it and pauses joining")
    row("Hotspot").set_active(False)
    wait(lambda: nmstate()["active"] is None)
    until_refreshed(lambda: "Join it with" not in rows())
    passed("hotspot turns off")
    s = nmstate(); s["conns"].append({"name": "Example VPN", "type": "vpn", "uuid": "u-vpn"}); write(s)
    show()
    row("Example VPN").set_active(True)
    wait(lambda: any(c.get("up") for c in nmstate()["conns"] if c["name"] == "Example VPN"))
    until_refreshed(lambda: row("Example VPN").get_active())
    row("Example VPN").set_active(False)
    wait(lambda: not any(c.get("up") for c in nmstate()["conns"] if c["name"] == "Example VPN"))
    passed("VPN switches on and off and the page reads it back")

    # ── radio off, blocked, no card ──────────────────────────────────────
    reset()
    show()
    row("Wi-Fi").set_active(False)
    wait(lambda: nmstate()["radio"] == "disabled")
    until_refreshed(lambda: "Turn Wi-Fi on" in html.unescape(row("Choose a network").get_subtitle()))
    assert "Join…" not in sum((labels(w) for ws in rows().values() for w in ws), [])
    passed("Wi-Fi off hides networks and explains how to see them")
    row("Wi-Fi").set_active(True)
    wait(lambda: nmstate()["radio"] == "enabled")
    reset(hw="disabled")
    show()
    assert "key or switch" in html.unescape(row("Wi-Fi").get_subtitle()) and "Choose a network" not in rows()
    passed("a hardware switch that blocks Wi-Fi is explained, with no dead switch")
    reset(device=None, active=None)
    show()
    r = rows()
    assert "no Wi-Fi card" in html.unescape(r["Wi-Fi"][0].get_subtitle())
    assert "Choose a network" not in r and "Join a hidden network" not in r
    assert "Cable (Ethernet)" in r and "Hotspot" not in r and "Example Home" in r   # saved ones stay reachable
    passed("no Wi-Fi card: explained, cable still shown, no Wi-Fi actions or empty hotspot offered; saved networks still listed")
    capture(win, "wifi-no-card")

    # ── search and privacy ───────────────────────────────────────────────
    reset()
    for query, title in (("hidden network", "Join a hidden network"), ("join wifi", "Choose a network"),
                         ("tailscale", "Private network (Tailscale)")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, query
        # by title: a slow computer may rebuild the page (a fresh scan) after the row got focus
        wait(lambda: focused_row_title(win) == title)
        assert dialog() is None
        passed("search focuses " + title + " without opening anything")
    win.search.set_text("")
    win.update_search()
    calls = (home / "nm-calls").read_text()
    assert all(p not in calls for p in (SECRET, WRONG, HIDDEN_SECRET, "new-pass-1"))
    assert not (home / "launched").exists() or "rofi" not in (home / "launched").read_text()
    passed("no password ever reached a command line")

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
grep -q 'prime-rofi' layer/bin/prime-wifi && { echo "  FAIL  prime-wifi still uses Rofi"; exit 1; }
grep -q 'exec "$BIN/prime-system-settings" --page network' layer/bin/prime-wifi && echo "  PASS  the bar's Wi-Fi icon opens Settings at Wi-Fi & Network"

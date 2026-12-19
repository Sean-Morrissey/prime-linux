#!/usr/bin/python3
"""Drive real Settings against real NetworkManager on simulated radios (mac80211_hwsim).
Run in the disposable guest only:  xvfb-run python3 vm-wifi-drive.py REPO OUTDIR before|after
Items are reported PASS/FAIL individually; one failure doesn't stop the rest."""
import html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, Gtk, GLib

repo, out, phase = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
out.mkdir(parents=True, exist_ok=True)
SECURE, HIDDEN = "Prime Test Secure", "Prime Test Hidden"
PW1, PW2, HPW, WRONG = "first-pass-1", "second-pass-3", "hidden-pass-2", "not-the-pass-9"
results = []

def sh(*a, check=False):
    return subprocess.run(a, capture_output=True, text=True, check=check).stdout.strip()

def wlan0():
    f = dict(l.split(":", 1) for l in sh("nmcli", "-t", "-f", "GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS", "device", "show", "wlan0").splitlines() if ":" in l)
    conn = f.get("GENERAL.CONNECTION", "")
    ssid = sh("nmcli", "-g", "802-11-wireless.ssid", "connection", "show", "id", conn) if conn and conn != "--" else ""
    return {"connected": f.get("GENERAL.STATE", "").startswith("100"), "conn": conn, "ssid": ssid,
            "ip": f.get("IP4.ADDRESS[1]", "")}

def saved():
    return [l.split(":")[0] for l in sh("nmcli", "-t", "-f", "NAME,TYPE", "connection", "show").splitlines() if ":802-11-wireless" in l]

def stored_psk(name):
    return sh("sudo", "nmcli", "-s", "-g", "802-11-wireless-security.psk", "connection", "show", "id", name)

def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()

def wait(until, seconds=60):
    ctx = GLib.MainContext.default()
    end = time.monotonic() + seconds
    while not until():
        if time.monotonic() > end:
            raise AssertionError("timed out waiting")
        ctx.iteration(False)
        time.sleep(.01)

def settle(s=.4):
    end = time.monotonic() + s
    wait(lambda: time.monotonic() > end)

def item(name):
    def deco(fn):
        def run(*a):
            t = time.monotonic()
            try:
                detail = fn(*a) or ""
                results.append({"item": name, "result": "PASS", "detail": detail, "seconds": round(time.monotonic() - t, 1)})
            except Exception as e:
                traceback.print_exc()
                results.append({"item": name, "result": "FAIL", "detail": f"{type(e).__name__}: {e}"[:300],
                                "seconds": round(time.monotonic() - t, 1)})
            print(results[-1], flush=True)
            for w in Gtk.Window.list_toplevels():
                if getattr(w, "prime_wifi", False) and w.get_visible():
                    w.prime_closed = True
                    w.destroy()
        return run
    return deco

settings = runpy.run_path(str(repo / "layer/bin/prime-system-settings"), run_name="VMWifi")
scope = settings["gui"].__globals__
real_nm_run = scope["nm_run"]
def logged_nm_run(cmd, stdin=None, timeout=60, job=None, watch=None):
    t0 = time.monotonic()
    rc, text = real_nm_run(cmd, stdin=stdin, timeout=timeout, job=job, watch=watch)
    text = f"({time.monotonic() - t0:.1f}s) " + text
    with open(out / "nm-run.log", "a") as log:          # command and nmcli's answer; the password went on stdin only
        log.write(f"{time.strftime('%H:%M:%S')} rc={rc} {' '.join(cmd)}\n  " + text.replace(chr(10), chr(10) + "  ") + "\n")
    return rc, text
scope["nm_run"] = logged_nm_run

def reset():
    subprocess.run(["sudo", "sed", "-i", f"s/^wpa_passphrase=.*/wpa_passphrase={PW1}/", "/etc/prime-ap/wlan1.conf"], check=True)
    subprocess.run(["sudo", "systemctl", "restart", "prime-ap@wlan1", "prime-ap@wlan2"], check=True)
    for n in saved():
        subprocess.run(["nmcli", "connection", "delete", "id", n], capture_output=True)
    for n in sh("nmcli", "-t", "-f", "NAME,TYPE", "connection", "show").splitlines():
        if n.endswith(":wireguard"):
            subprocess.run(["nmcli", "connection", "delete", "id", n.split(":")[0]], capture_output=True)
    time.sleep(3)
    subprocess.run(["nmcli", "device", "wifi", "rescan"], capture_output=True)
    time.sleep(4)

def audit(win):
    win.set_default_size(1080, 1150)
    page = lambda: win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.ActionRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def show():
        win.show("network")
        settle(.1)
    def button_in(title, label):
        show()
        for r in rows().get(title, []):
            for w in walk(r):
                if isinstance(w, Gtk.Button) and w.get_label() == label:
                    return w
        raise AssertionError(f"no {label} on {title}")
    def dialog():
        found = [w for w in Gtk.Window.list_toplevels() if getattr(w, "prime_wifi", False) and w.get_visible()]
        return found[-1] if found else None
    def capture(widget, name):
        settle(.6)
        snap = Gtk.Snapshot()
        Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
        widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(out / f"{name}.png"))
    def until_page(cond, seconds=30):
        def ok():
            show()
            return cond()
        wait(ok, seconds)
    def open_dialog(title, label):
        button_in(title, label).emit("clicked")
        wait(lambda: dialog() is not None, 10)
        return dialog()

    if phase == "before":
        reset()
        @item("1. join a secured network (real NetworkManager, DHCP address)")
        def join():
            def listed():
                show()
                return SECURE in [getattr(w, "prime_network", None) for w in walk(page())]
            end = time.monotonic() + 45
            while not listed():
                assert time.monotonic() < end, "the secured network never appeared in the list"
                button_in("Choose a network", "Look again").emit("clicked")
                settle(5)
            names = [getattr(w, "prime_network", None) for w in walk(page())]
            d = open_dialog(SECURE, "Join…")
            f = d.prime_rows
            # wrong password first — item 2 judges the retry
            f["password"].set_text(WRONG)
            f["join"].emit("clicked")
            wait(lambda: not f["join"].get_sensitive(), 5)
            wait(lambda: f["join"].get_sensitive() or not d.get_visible(), 90)
            global wrong_status, wrong_saved, wrong_visible
            wrong_status, wrong_visible = f["status"].get_label(), d.get_visible()
            wrong_saved = SECURE in saved()
            capture(d, "vm-wrong-password")
            f["password"].set_text(PW1)
            f["join"].emit("clicked")
            wait(lambda: not d.get_visible(), 90)
            s = wlan0()
            assert s["connected"] and s["ssid"] == SECURE and s["ip"].startswith("10.91."), s
            until_page(lambda: SECURE in html.unescape(rows()["Wi-Fi"][0].get_subtitle()))
            capture(win, "vm-connected")
            return f"wlan0 connected to {SECURE}, address {s['ip']}"
        join()

        @item("2. wrong password: told so, dialog stays, nothing half-saved, then retry joins")
        def wrong():
            assert wrong_visible, "dialog closed after the wrong password"
            assert "didn't accept" in wrong_status, f"status was: {wrong_status!r}"
            assert not wrong_saved, "a profile was left behind after the wrong password"
            assert wlan0()["ssid"] == SECURE
            return f"message: {wrong_status!r}"
        wrong()

        @item("2b. disconnect and reconnect a saved network")
        def disc():
            button_in(SECURE, "Disconnect").emit("clicked")
            wait(lambda: not wlan0()["connected"], 30)
            assert SECURE in saved()
            button_in(SECURE, "Connect").emit("clicked")
            wait(lambda: wlan0()["ssid"] == SECURE, 60)
            return "down then up, profile kept"
        disc()

        @item("3. hidden network by exact name")
        def hidden():
            d = open_dialog("Join a hidden network", "Join…")
            f = d.prime_rows
            f["name"].set_text(HIDDEN)
            f["password"].set_text(HPW)
            f["join"].emit("clicked")
            wait(lambda: not d.get_visible() or (f["join"].get_sensitive() and "Joining" not in f["status"].get_label()), 90)
            assert not d.get_visible(), f"dialog still open: {f['status'].get_label()!r}"
            s = wlan0()
            assert s["connected"] and s["ssid"] == HIDDEN and s["ip"].startswith("10.92."), s
            return f"wlan0 connected to the hidden network, address {s['ip']}"
        hidden()

        @item("3b. forget a saved network (confirmation, real profile removed)")
        def forget():
            show()
            b = button_in(HIDDEN, "Forget…")
            b.emit("clicked")
            wait(lambda: win.get_visible_dialog() is not None, 5)
            dlg = win.get_visible_dialog(); dlg.emit("response", "yes"); dlg.force_close()
            wait(lambda: HIDDEN not in saved(), 30)
            wait(lambda: wlan0()["ssid"] in ("", SECURE), 60)
            return "profile deleted"
        forget()

        @item("4. hotspot: on, a second radio joins it and reaches this computer, then off")
        def hotspot():
            show()
            rows()["Hotspot"][0].set_active(True)
            wait(lambda: wlan0()["conn"] == "Hotspot", 60)
            until_page(lambda: "Join it with" in rows())
            capture(win, "vm-hotspot")
            pw = sh("nmcli", "-g", "802-11-wireless-security.psk", "connection", "show", "id", "Hotspot", "-s")
            ssid = sh("nmcli", "-g", "802-11-wireless.ssid", "connection", "show", "id", "Hotspot")
            conf = Path("/tmp/peer.conf")
            conf.write_text(f'ctrl_interface=/run/wpa-peer\nnetwork={{\n ssid="{ssid}"\n psk="{pw}"\n}}\n')
            phy = "phy" + sh("iw", "dev", "wlan3", "info").split("wiphy", 1)[1].split()[0] if Path("/sys/class/net/wlan3").exists() else ""
            ns = ["sudo", "ip", "netns", "exec", "peer"]
            if phy:                                  # the peer gets its own network stack, like a separate phone
                subprocess.run(["sudo", "ip", "netns", "add", "peer"], capture_output=True)
                subprocess.run(["sudo", "iw", "phy", phy, "set", "netns", "name", "peer"], check=True, capture_output=True)
            try:
                subprocess.run(ns + ["wpa_supplicant", "-B", "-i", "wlan3", "-c", str(conf), "-P", "/run/wpa-peer.pid"],
                               check=True, capture_output=True)
                end = time.monotonic() + 40
                while "Connected to" not in subprocess.run(ns + ["iw", "dev", "wlan3", "link"], capture_output=True, text=True).stdout:
                    assert time.monotonic() < end, "peer never associated"
                    time.sleep(1)
                subprocess.run(ns + ["ip", "link", "set", "wlan3", "up"], capture_output=True)
                subprocess.run(ns + ["ip", "addr", "add", "10.42.0.77/24", "dev", "wlan3"], capture_output=True)
                ping = subprocess.run(ns + ["ping", "-c", "3", "-W", "2", "10.42.0.1"], capture_output=True)
                assert ping.returncode == 0, "peer associated but couldn't reach the hotspot"
            finally:
                subprocess.run(["sudo", "sh", "-c", "kill $(cat /run/wpa-peer.pid) 2>/dev/null"], capture_output=True)
                subprocess.run(ns + ["ip", "addr", "flush", "dev", "wlan3"], capture_output=True)
                conf.unlink(missing_ok=True)
                if wlan0()["conn"] == "Hotspot" and not rows().get("Hotspot"):
                    subprocess.run(["nmcli", "connection", "down", "id", "Hotspot"], capture_output=True)
            show()
            if rows()["Hotspot"][0].get_active():
                rows()["Hotspot"][0].set_active(False)
            wait(lambda: wlan0()["conn"] != "Hotspot", 30)
            until_page(lambda: "Join it with" not in rows())
            wait(lambda: wlan0()["ssid"] == SECURE, 60)
            return "peer associated and pinged 10.42.0.1; hotspot off; back on the saved network"
        hotspot()

        @item("5. VPN: add a WireGuard file, switch on (interface up), off, remove")
        def vpn():
            key = sh("wg", "genkey"); peer = sh("sh", "-c", "wg genkey | wg pubkey")
            f = Path("/tmp/prime-test-wg.conf")
            f.write_text(f"[Interface]\nPrivateKey = {key}\nAddress = 10.99.0.2/32\n\n[Peer]\nPublicKey = {peer}\n"
                         f"AllowedIPs = 10.99.0.0/24\nEndpoint = 10.91.0.1:51820\n")
            button_in("Add a VPN from a file", "Choose file…").emit("clicked")
            chooser = lambda: next((w for w in Gtk.Window.list_toplevels()
                                    if isinstance(w, Gtk.FileChooserDialog) and w.get_visible()), None)
            wait(lambda: chooser() is not None, 15)
            c = chooser()
            c.set_file(Gio.File.new_for_path(str(f)))
            wait(lambda: c.get_file() is not None and c.get_file().get_path() == str(f), 15)
            settle(1)
            c.response(Gtk.ResponseType.ACCEPT)
            wait(lambda: "prime-test-wg" in sh("nmcli", "-t", "-f", "NAME", "connection", "show"), 30)
            f.unlink()
            until_page(lambda: "prime-test-wg" in rows())
            rows()["prime-test-wg"][0].set_active(True)
            wait(lambda: "prime-test-wg" in sh("nmcli", "-t", "-f", "NAME", "connection", "show", "--active"), 30)
            assert "prime-test-wg" in sh("ip", "-br", "link"), "no WireGuard interface"
            until_page(lambda: rows()["prime-test-wg"][0].get_active())
            rows()["prime-test-wg"][0].set_active(False)
            wait(lambda: "prime-test-wg" not in sh("nmcli", "-t", "-f", "NAME", "connection", "show", "--active"), 30)
            show()
            b = button_in("Remove prime-test-wg", "Remove…")
            b.emit("clicked")
            wait(lambda: win.get_visible_dialog() is not None, 5)
            dlg = win.get_visible_dialog(); dlg.emit("response", "yes"); dlg.force_close()
            wait(lambda: "prime-test-wg" not in sh("nmcli", "-t", "-f", "NAME", "connection", "show"), 30)
            return "imported, interface came up, went down, removed (no real peer: proves NetworkManager state, not traffic)"
        vpn()

        @item("6a. access point password changes; Connect asks for the new one and joins")
        def newpw():
            subprocess.run(["sudo", "sed", "-i", f"s/^wpa_passphrase=.*/wpa_passphrase={PW2}/", "/etc/prime-ap/wlan1.conf"], check=True)
            subprocess.run(["sudo", "systemctl", "restart", "prime-ap@wlan1"], check=True)
            wait(lambda: not wlan0()["connected"] or wlan0()["ssid"] != SECURE, 60)
            subprocess.run(["nmcli", "connection", "down", "id", SECURE], capture_output=True)
            time.sleep(3)
            button_in(SECURE, "Connect").emit("clicked")
            wait(lambda: dialog() is not None, 90)
            d = dialog(); f = d.prime_rows
            msg = f["status"].get_label()
            assert "changed" in msg, msg
            f["password"].set_text(PW2)
            f["join"].emit("clicked")
            wait(lambda: not d.get_visible() or (f["join"].get_sensitive() and "Joining" not in f["status"].get_label()), 90)
            assert not d.get_visible(), f"dialog still open: {f['status'].get_label()!r}"
            s = wlan0()
            assert s["ssid"] == SECURE and s["connected"], s
            same = stored_psk(SECURE) == PW2
            Path(out / "psk-saved").write_text("yes" if same else "no")
            assert same, "connected, but the new password was not saved to the profile"
            return "asked with the changed-password message, connected, new password stored in the profile"
        newpw()

    else:
        @item("6b. after reboot: joins by itself with the updated password, and Settings shows it")
        def after():
            end = time.monotonic() + 90
            while not (wlan0()["connected"] and wlan0()["ssid"] == SECURE):
                assert time.monotonic() < end, f"not reconnected after reboot: {wlan0()}"
                time.sleep(2)
            show()
            until_page(lambda: SECURE in html.unescape(rows()["Wi-Fi"][0].get_subtitle()))
            capture(win, "vm-after-reboot")
            return f"autoconnected at boot, address {wlan0()['ip']}"
        after()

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
    settings["gui"]()
(out / f"results-{phase}.json").write_text(json.dumps(results, indent=1))
print("RESULTS", json.dumps(results))
sys.exit(1 if errors or any(r["result"] == "FAIL" for r in results) else 0)

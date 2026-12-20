"""Drive the real Settings › Privacy & Security inside a disposable Prime guest's
Hyprland session: real ufw, real sshd, real pkexec answered by a polkit rule.
Run by tests/vm/pages/security.sh; writes ~/sec-out/results.txt and screenshots.
Switching remote sign-in off cuts the guest's SSH, so this runs detached and
turns it back on itself — through the page, the way a person would."""
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, os, runpy, subprocess, sys, time, traceback
faulthandler.dump_traceback_later(600, exit=True)
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

out = Path.home() / "sec-out"
out.mkdir(exist_ok=True)
results = out / "results.txt"
results.write_text("")
fails = 0

def note(ok, label):
    global fails
    fails += 0 if ok else 1
    with results.open("a") as f:
        f.write(f"{'PASS' if ok else 'FAIL'}  {label}\n")

def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout

def polkit(answer):  # yes | no: the guest's test rule for pkexec
    rule = "/etc/polkit-1/rules.d/90-test-pkexec.rules"
    text = ('polkit.addRule(function(a, s) { if (a.id == "org.freedesktop.policykit.exec" && s.user == "%s") '
            'return polkit.Result.%s; });\n' % (os.environ["USER"], answer.upper()))
    subprocess.run(["sudo", "tee", rule], input=text, text=True, capture_output=True, check=True)
    time.sleep(2)   # polkitd rereads its rules when the folder changes

def ufw_active():
    return "Status: active" in run("sudo", "ufw", "status")

def sshd(what):
    return subprocess.run(["systemctl", what, "--quiet", "sshd.service"]).returncode == 0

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
            return False
        ctx.iteration(False)
        time.sleep(.01)
    return True

def settle(s=.4):
    end = time.monotonic() + s
    wait(lambda: time.monotonic() > end)

def capture(widget, name):
    widget.toasts.dismiss_all()
    settle(.8)
    snap = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
    widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(out / (name + ".png")))

app_path = Path.home() / ".local/share/prime-linux/layer/bin/prime-system-settings"
settings = runpy.run_path(str(app_path), run_name="PrimeSecurityVM")

seen = []          # the page's toasts, for a failed step's notes

def step(label, fn):
    try:
        good = bool(fn())
        if not good:
            label += ("\n      toasts: " + " | ".join(seen[-4:]) + "\n      sshd: "
                      + run("systemctl", "is-active", "sshd.service", "sshd.socket").replace("\n", " ")
                      + run("systemctl", "is-enabled", "sshd.service", "sshd.socket").replace("\n", " ")
                      + "\n      ufw: " + run("sudo", "ufw", "status").replace("\n", " / ")[:400])
        note(good, label)
    except Exception:
        note(False, label + "\n" + "".join("      " + l for l in traceback.format_exc().splitlines(True)[-6:]))

def audit(win):
    win.set_default_size(1000, 1000)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), seen.append(text), real_toast(text))[2]
    page = lambda: win.content_view.get_content()
    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.PreferencesRow) and w.get_visible():
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    row = lambda t: rows()[t][0]
    def picked(t):
        r = row(t)
        seen.append(f"[{t} shows {r.get_model().get_string(r.get_selected())}]")
        return r.get_model().get_string(r.get_selected())
    def pick(t, label):
        m = row(t).get_model()
        row(t).set_selected([m.get_string(i) for i in range(m.get_n_items())].index(label))
    def toast(text, seconds=150):       # the toasts since the last action (each action clears them)
        ok = wait(lambda: any(text in t for t in toasts), seconds)
        settle(1)
        return ok
    hero = lambda: page().prime_hero
    def show():
        win.show("security")
        settle(1)

    show()
    step("as found: firewall switch on, remote sign-in 'From my home network' — the guest's real ufw and sshd",
         lambda: ufw_active() and sshd("is-active") and row("Firewall").get_active()
         and picked("Remote sign-in") == "From my home network")
    capture(win, "security-vm-as-found")

    polkit("no")
    toasts.clear()
    row("Firewall").set_active(False)
    step("password refused by polkit: says it couldn't, ufw still active, switch back on",
         lambda: toast("Couldn't change the firewall") and ufw_active() and row("Firewall").get_active())

    polkit("yes")
    toasts.clear()
    row("Firewall").set_active(False)
    step("firewall off through pkexec: sshd stopped first, so SSH is never left open; real ufw inactive; "
         "remote sign-in reads Off; red card",
         lambda: toast("Firewall is off — remote sign-in went off with it") and not ufw_active()
         and not sshd("is-active") and not sshd("is-enabled") and not row("Firewall").get_active()
         and picked("Remote sign-in") == "Off" and hero().has_css_class("tone-bad"))
    capture(win, "security-vm-firewall-off")

    toasts.clear()
    row("Firewall").set_active(True)
    step("firewall on applies Prime's protection: ufw active, switch on, sign-in stays Off",
         lambda: toast("Firewall is on", 240) and ufw_active() and row("Firewall").get_active()
         and picked("Remote sign-in") == "Off" and not sshd("is-active"))

    toasts.clear()
    pick("Remote sign-in", "From my home network")
    def reaches22(to):                 # "22/tcp", "22", "20:30/tcp", "80,22/tcp", "Anywhere", "OpenSSH"…
        port, _, proto = to.split(" ")[0].partition("/")
        if proto not in ("", "tcp"):
            return False
        if port in ("Anywhere", "OpenSSH", "22"):
            return True
        for p in port.split(","):
            a, _, b = p.partition(":")
            if a.isdigit() and int(a) <= 22 <= int(b or a):
                return True
        return False
    def ssh_sources():                 # every source `ufw status` lets reach 22/tcp
        out = []
        for l in run("sudo", "ufw", "status").splitlines():
            cols = [c for c in l.split("  ") if c.strip()]
            if len(cols) >= 3 and "ALLOW" in cols[1] and reaches22(cols[0].strip()):
                out.append(cols[2].strip())
        return out
    lan = {"10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fe80::/10", "fd00::/8"}
    def home_only():
        said = toast("Remote sign-in: home network only", 120)
        src = ssh_sources()
        parts = {"toast": said, "sshd": sshd("is-active") and sshd("is-enabled"),
                 "every home network": lan <= set(src), "nothing else": set(src) <= lan,
                 "sign-in": picked("Remote sign-in") == "From my home network"}
        seen.append(str(parts) + " " + str(src))
        return all(parts.values())
    step("remote sign-in from the home network: sshd started and enabled; real ufw lets port 22 in from "
         "every home network and from nowhere else", home_only)

    run("sudo", "ufw", "allow", "20:30/tcp")            # a wide rule someone added: reaches 22 from anywhere
    show()
    toasts.clear()
    step("a port range open to every network that covers 22: Settings shows 'Any network', not home only",
         lambda: picked("Remote sign-in") == "Any network")
    pick("Remote sign-in", "From my home network")
    step("and asking for home network only is refused while that rule is there — not reported as done",
         lambda: toast("Couldn't change remote sign-in", 120))
    run("sudo", "ufw", "--force", "delete", "allow", "20:30/tcp")
    show()

    toasts.clear()
    pick("Remote sign-in", "Off")
    step("remote sign-in Off: sshd really stopped and disabled",
         lambda: toast("Remote sign-in is off") and not sshd("is-active") and not sshd("is-enabled")
         and picked("Remote sign-in") == "Off")
    capture(win, "security-vm-ssh-off")

    toasts.clear()
    pick("Remote sign-in", "From my home network")
    step("remote sign-in back on for the home network: sshd running and enabled again",
         lambda: toast("Remote sign-in: home network only") and sshd("is-active") and sshd("is-enabled")
         and picked("Remote sign-in") == "From my home network")
    capture(win, "security-vm-final")

errors = []
def exercise(app):
    try:
        audit(app.get_active_window())
    except Exception:
        note(False, "driver crashed\n" + traceback.format_exc())
    finally:
        if not sshd("is-active"):                       # never leave the guest unreachable
            subprocess.run(["sudo", "systemctl", "enable", "--now", "sshd.service"])
        subprocess.run(["sudo", "rm", "-f", "/etc/polkit-1/rules.d/90-test-pkexec.rules"])
        with results.open("a") as f:
            f.write(f"DONE {fails}\n")
        app.quit()
    return False

real_run = Adw.Application.run
def launch(app, args):
    GLib.timeout_add(500, exercise, app)
    return real_run(app, args)
with patch.object(Adw.Application, "run", launch):
    settings["gui"]()

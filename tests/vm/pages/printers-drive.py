"""Drive the real Settings › Printers inside a disposable Prime guest's Hyprland
session: real CUPS, real Avahi, and a real network printer (CUPS's own
ippeveprinter, announcing itself the way an office printer does). Avahi is
switched on from the page through pkexec (a polkit rule says yes) — Avahi, and
nss-mdns for printer.local names; the printer
is found, added through prime-printer, made the default, sent a test page that
reaches it, and removed. Run by tests/vm/pages/printers.sh."""
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, os, runpy, shutil, subprocess, time, traceback
faulthandler.dump_traceback_later(600, exit=True)
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

out = Path.home() / "printers-out"
out.mkdir(exist_ok=True)
results = out / "results.txt"
results.write_text("")
spool = Path("/tmp/ipp-spool")
fails = 0
seen = []

def note(ok, label):
    global fails
    fails += 0 if ok else 1
    with results.open("a") as f:
        f.write(f"{'PASS' if ok else 'FAIL'}  {label}\n")

def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout

def polkit(answer):
    rule = "/etc/polkit-1/rules.d/90-test-pkexec.rules"
    text = ('polkit.addRule(function(a, s) { if (a.id == "org.freedesktop.policykit.exec" && s.user == "%s") '
            'return polkit.Result.%s; });\n' % (os.environ["USER"], answer.upper()))
    subprocess.run(["sudo", "tee", rule], input=text, text=True, capture_output=True, check=True)
    time.sleep(2)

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

def settle(s=.5):
    end = time.monotonic() + s
    wait(lambda: time.monotonic() > end)

def capture(widget, name):
    widget.toasts.dismiss_all()
    settle(.8)
    snap = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
    widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(out / (name + ".png")))

def step(label, fn):
    try:
        good = bool(fn())
        if not good:
            label += "\n      seen: " + " | ".join(seen[-6:]) + "\n      lpstat: " + run("lpstat", "-p", "-d").replace("\n", " / ")
        note(good, label)
    except Exception:
        note(False, label + "\n" + "".join("      " + l for l in traceback.format_exc().splitlines(True)[-6:]))

app_path = Path.home() / ".local/share/prime-linux/layer/bin/prime-system-settings"
settings = runpy.run_path(str(app_path), run_name="PrimePrintersVM")
g = settings["gui"].__globals__
BIN = str(app_path.parent)

def launch(*cmd):
    """What the page hands to prime-printer, run here and now (its Prime window would do the same)."""
    seen.append("launch " + " ".join(cmd))
    if cmd and cmd[0] == "prime-printer":
        r = subprocess.run([os.path.join(BIN, "prime-printer"), *cmd[1:]], env={**os.environ, "PRIME_PANEL": "1"},
                           capture_output=True, text=True, timeout=120)
        seen.append(r.stdout.strip().replace("\n", " "))
g["launch"] = launch
printer = None

def audit(win):
    global printer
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
    def press(t, label):
        next(w for w in walk(row(t)) if isinstance(w, Gtk.Button) and w.get_label() == label).emit("clicked")
    def toast(text, seconds=90):
        good = wait(lambda: any(text in t for t in toasts), seconds)
        settle(1)
        return good
    def show():
        win.show("printers")
        settle(1.5)

    polkit("yes")
    show()
    step("as found: no printers yet, and finding printers is switched off (Avahi isn't on in a fresh install)",
         lambda: "No printers yet" in rows() and "Finding printers is switched off" in rows())
    capture(win, "printers-vm-as-found")
    toasts.clear()
    press("Finding printers is switched off", "Switch on")
    step("Switch on through pkexec: avahi-daemon running and enabled, nss-mdns installed and in nsswitch.conf; the row goes",
         lambda: toast("Finding printers is on", 240) and run("systemctl", "is-active", "avahi-daemon").strip() == "active"
         and run("systemctl", "is-enabled", "avahi-daemon").strip() == "enabled"
         and subprocess.run(["pacman", "-Qq", "nss-mdns"], capture_output=True).returncode == 0
         and "mdns_minimal [NOTFOUND=return]" in Path("/etc/nsswitch.conf").read_text()
         and "Finding printers is switched off" not in rows())

    shutil.rmtree(spool, ignore_errors=True); spool.mkdir()
    printer = subprocess.Popen(["ippeveprinter", "-p", "8631", "-d", str(spool), "-k", "-f", "application/pdf",
                                "-m", "Office Laser", "-M", "Example", "Example Office Printer"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(4)
    toasts.clear()
    press("Look for printers", "Look")
    step("Look: the network printer is found by the name it announces",
         lambda: wait(lambda: "Example Office Printer" in rows(), 60))
    capture(win, "printers-vm-found")
    press("Example Office Printer", "Add")
    show()
    step("Add (prime-printer, administrator rights through sudo): CUPS has it, and the page lists it Ready",
         lambda: "Example_Office_Printer" in run("lpstat", "-p") and "Example Office Printer" in rows()
         and "Ready" in html.unescape(row("Example Office Printer").get_subtitle() or ""))
    sub = html.unescape(row("Example Office Printer").get_subtitle() or "")
    if not sub.startswith("Default printer"):
        press("Example Office Printer", "Make default")
        settle(2)
        show()
    step("Make default: lpstat -d names it, and the page says Default printer",
         lambda: "Example_Office_Printer" in run("lpstat", "-d")
         and html.unescape(row("Example Office Printer").get_subtitle() or "").startswith("Default printer"))
    toasts.clear()
    press("Example Office Printer", "Test page")
    step("Test page: CUPS sends it and the printer really receives it (a job file in its spool)",
         lambda: toast("Test page sent to Example Office Printer") and
         wait(lambda: any(spool.rglob("*.pdf")) or any(p.is_file() for p in spool.rglob("*")), 90))
    capture(win, "printers-vm-added")
    press("Example Office Printer", "Remove")
    show()
    step("Remove: gone from CUPS and from the page",
         lambda: "Example_Office_Printer" not in run("lpstat", "-p") and "Example Office Printer" not in rows())

def exercise(app):
    try:
        audit(app.get_active_window())
    except Exception:
        note(False, "driver crashed\n" + traceback.format_exc())
    finally:
        if printer is not None:
            printer.terminate()
        subprocess.run(["sudo", "lpadmin", "-x", "Example_Office_Printer"], capture_output=True)
        subprocess.run(["sudo", "systemctl", "disable", "--now", "avahi-daemon.service", "avahi-daemon.socket"], capture_output=True)
        subprocess.run(["sudo", "rm", "-f", "/etc/polkit-1/rules.d/90-test-pkexec.rules"])
        with results.open("a") as f:
            f.write(f"DONE {fails}\n")
        app.quit()
    return False

real_run = Adw.Application.run
def go(app, args):
    GLib.timeout_add(500, exercise, app)
    return real_run(app, args)
with patch.object(Adw.Application, "run", go):
    settings["gui"]()

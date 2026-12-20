"""Inside the guest's Hyprland session: open Settings → Keyboard → Keyboard shortcuts,
start changing Files, and report what the shortcut recorder sees to /tmp/rec.json
five times a second (the keys it holds, its note, whether the desktop's shortcuts
are paused), until /tmp/rec.stop appears. The host presses the keys through QEMU.
    python3 recorder.py LAYER_DIR"""
import html, json, os, runpy, sys, time
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, GLib, Gtk

out, stop = Path("/tmp/rec.json"), Path("/tmp/rec.stop")
stop.unlink(missing_ok=True)
paused = []
real_inhibit, real_restore = Gdk.Toplevel.inhibit_system_shortcuts, Gdk.Toplevel.restore_system_shortcuts
Gdk.Toplevel.inhibit_system_shortcuts = lambda s, e: (paused.append("pause"), real_inhibit(s, e))[1]
Gdk.Toplevel.restore_system_shortcuts = lambda s: (paused.append("resume"), real_restore(s))[1]
CAP = getattr(Adw, "ShortcutLabel", None) or Gtk.ShortcutLabel


def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()


def step(win, phase=[0], dlg=[None], t0=[time.monotonic()]):
    if phase[0] == 0:
        win.show("keyboard")
        r = next(w for w in walk(win.content_view.get_content())
                 if isinstance(w, Adw.ActionRow) and html.unescape(w.get_title()) == "Keyboard shortcuts")
        next(w for w in walk(r) if isinstance(w, Gtk.Button)).emit("clicked")
        phase[0] = 1
        return True
    tops = [w for w in Gtk.Window.list_toplevels() if isinstance(w, Adw.Window) and w is not win and w.get_visible()]
    if phase[0] == 1 and tops:
        sw = tops[0]
        next(r for r in sw.rows if r.item["description"] == "Files").emit("activated")
        phase[0] = 2
        return True
    if phase[0] == 2:
        d = next((w for w in tops if w.get_title() == "Change shortcut"), None)
        if d is not None:
            dlg[0] = d
        d = dlg[0]
        out.write_text(json.dumps({
            "dialog": bool(d and d.get_visible()),
            "caps": [w.get_accelerator() for w in walk(d) if isinstance(w, CAP)] if d else [],
            "note": " ".join(w.get_text() for w in walk(d) if isinstance(w, Gtk.Label)) if d else "",
            "paused": paused, "active": bool(d and d.is_active())}))
    if stop.exists() or time.monotonic() - t0[0] > 240:
        win.get_application().quit()
        return False
    return True


settings = runpy.run_path(os.path.join(sys.argv[1], "bin/prime-system-settings"), run_name="PrimeRecorder")
run = Adw.Application.run


def launch(app, args):
    GLib.timeout_add(1500, lambda: (GLib.timeout_add(200, step, app.get_active_window()), False)[1])
    return run(app, args)


with patch.object(Adw.Application, "run", launch):
    settings["gui"]()

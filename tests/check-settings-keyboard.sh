#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Keyboard in Settings, clicked and typed for real in Xvfb. Layouts are read back
# from the keyboard.conf the toolbox writes; shortcuts from the marked block of
# hyprland.conf (the unbind/bind lines Hyprland reads) and settings.json. The
# shortcut recorder gets real key presses (xdotool through XTEST), so the key
# translation, Esc-to-cancel and the pause of the desktop's own shortcuts are the
# ones a person gets. Nothing on this machine changes: HOME is a temporary folder
# and there is no Hyprland here, so nothing is reloaded. Real Hyprland, with the
# keys pressed in a VM, is proven in tests/vm/keyboard/.
#   bash tests/check-settings-keyboard.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xdotool >/dev/null || { echo "needs xdotool"; exit 1; }
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
trap 'remove_test_dir "$tmp"' EXIT
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"   # the toolbox edits its own block in this file
printf '#!/bin/bash\n:\n' > "$tmp/bin/notify-send"
printf '#!/bin/bash\necho "$*" >> "$HOME/pkill.log"\n' > "$tmp/bin/pkill"
printf '#!/bin/bash\necho "hyprctl $*" >> "$HOME/leak.log"\n' > "$tmp/bin/hyprctl"
chmod +x "$tmp/bin/"*

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 300 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, json, os, re, runpy, subprocess, sys, time, traceback
faulthandler.dump_traceback_later(280, exit=True)   # a hang says where it is
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("GdkX11", "4.0")
from gi.repository import Adw, Gdk, GdkX11, Gtk, GLib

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

def block():
    """The bind lines of the Prime block in hyprland.conf: what Hyprland will read."""
    t = (home / ".config/hypr/hyprland.conf").read_text()
    m = re.search(r">>> Prime settings >>>(.*?)<<< Prime settings", t, re.S)
    return [l.strip() for l in (m.group(1) if m else "").splitlines() if re.match(r"\s*(un)?bind", l)]

def state():
    p = home / ".config/prime/settings.json"
    return json.loads(p.read_text()) if p.exists() else {}

def kb_layout():
    p = home / ".config/hypr/keyboard.conf"
    m = re.search(r"kb_layout = (\S+)", p.read_text()) if p.exists() else None
    return m.group(1) if m else None

# the desktop's own shortcuts are paused only while the recorder listens
inhibits = []
real_inhibit, real_restore = Gdk.Toplevel.inhibit_system_shortcuts, Gdk.Toplevel.restore_system_shortcuts
Gdk.Toplevel.inhibit_system_shortcuts = lambda self, ev: (inhibits.append("pause"), real_inhibit(self, ev))[1]
Gdk.Toplevel.restore_system_shortcuts = lambda self: (inhibits.append("resume"), real_restore(self))[1]

def press(window, *keys):
    """Real key presses into a window, through the X server."""
    settle(.2)
    xid = GdkX11.X11Surface.get_xid(window.get_surface())
    subprocess.run(["xdotool", "windowfocus", "--sync", str(xid)], check=True)
    settle(.2)
    for k in keys:
        subprocess.run(["xdotool", "key", "--clearmodifiers", k], check=True)
        settle(.35)

CAP = getattr(Adw, "ShortcutLabel", None) or Gtk.ShortcutLabel
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeKeyboardUI")

def audit(win):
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
    def row(title, root=None):
        return rows(root)[title][0]
    def sub(title, root=None):
        return html.unescape(row(title, root).get_subtitle() or "")
    def button(r, label):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label() == label)
    def has_button(r, label):
        return any(isinstance(w, Gtk.Button) and w.get_label() == label and w.get_visible() for w in walk(r))
    def groups(root=None):
        return {html.unescape(w.get_title()): w for w in walk(root or page())
                if isinstance(w, Adw.PreferencesGroup) and w.get_title()}
    def show():
        win.show("keyboard")
        settle(.3)
    seen = set()
    def top():
        """The window that just opened."""
        fresh = lambda: [w for w in Gtk.Window.list_toplevels()
                         if isinstance(w, Adw.Window) and w is not win and w.get_visible() and id(w) not in seen]
        wait(lambda: fresh())
        w = fresh()[0]
        seen.add(id(w))
        return w
    def gone(d):
        wait(lambda: not d.get_visible())
    def caps(root):
        return [w.get_accelerator() for w in walk(root) if isinstance(w, CAP)]

    # ── layouts ──────────────────────────────────────────────────────────
    show()
    g = groups()["Layouts"]
    assert "English (US)" in rows(g) and sub("English (US)", g) == "", rows(g).keys()
    assert not has_button(row("English (US)"), "Remove")
    passed("one layout: shown by name, and it can't be removed (there'd be nothing to type with)")
    capture(win, "keyboard-page")
    button(row("Add a layout"), "Add…").emit("clicked")
    pk = top()
    names = [html.unescape(r.get_title()) for r in walk(pk.list) if isinstance(r, Adw.ActionRow)]
    assert len(names) > 40 and "English (US)" not in names, len(names)
    pk.search.set_text("german")
    settle(.3)
    vis = [r for r in walk(pk.list) if isinstance(r, Adw.ActionRow) and r.get_child_visible()]
    assert vis and all("german" in r.words for r in vis), [r.get_title() for r in vis]
    capture(pk, "keyboard-add-layout")
    de = next(r for r in vis if r.code == "de")
    de.emit("activated")
    settle(.6)
    assert kb_layout() == "us,de", kb_layout()
    show()
    g = groups()["Layouts"]
    assert "German" in rows(g) and "Super+Ctrl+Space" in g.get_description(), g.get_description()
    assert sub("English (US)", g) == "us · Default" and has_button(row("German"), "Make default")
    passed("Add a layout: searchable by name, the pick lands in keyboard.conf (us,de) and Super+Ctrl+Space is named")
    button(row("German"), "Make default").emit("clicked")
    settle(.6)
    assert kb_layout() == "de,us", kb_layout()
    show()
    assert sub("German") == "de · Default"
    passed("Make default puts that layout first (the one you start with)")
    for code in ("fr", "es"):
        settings["toolbox"]("change_setting", {"setting": "keyboard_layout", "value": kb_layout() + "," + code})
    show()
    assert not has_button(row("Add a layout"), "Add…") and "Up to 4" in sub("Add a layout")
    passed("four layouts is the most there can be: Add says so instead of failing later")
    for name in ("French", "Spanish", "German"):
        button(row(name), "Remove").emit("clicked")
        settle(.5)
        show()
    assert kb_layout() == "us" and list(rows(groups()["Layouts"])) == ["English (US)", "Add a layout"]
    passed("Remove takes a layout out, back down to one")
    win.show("region"); settle(.3)
    assert sub("Keyboard layouts") == "English (US)", sub("Keyboard layouts")
    passed("Language & Region names the layout instead of showing its code")
    show()

    # ── typing ───────────────────────────────────────────────────────────
    for title, value, key, line in (("Repeat delay", 400, "key_repeat_delay", "repeat_delay = 400"),
                                    ("Repeat speed", 40, "key_repeat_rate", "repeat_rate = 40")):
        adj = next(w for w in walk(row(title)) if isinstance(w, Gtk.Scale)).get_adjustment()
        adj.set_value(value)
        settle(1.2)
        conf = (home / ".config/hypr/hyprland.conf").read_text()
        assert state()["settings"].get(key) == value and line in conf, (key, state()["settings"])
    show()
    assert next(w for w in walk(row("Repeat delay")) if isinstance(w, Gtk.Scale)).get_value() == 400
    passed("repeat delay and speed land in the input block Hyprland reads, and the page reads them back")
    assert isinstance(row("Try it here"), Adw.EntryRow)
    passed("a box to try the repeat out in, right under the sliders")

    # ── every shortcut ───────────────────────────────────────────────────
    button(row("Keyboard shortcuts"), "Change…").emit("clicked")
    sw = top()
    secs = list(groups(sw.page))
    assert {"Apps", "Windows", "Workspaces", "Screenshots"} <= set(secs), secs
    files = row("Files", sw.page)
    assert caps(files) == ["<Super>e"], caps(files)
    total = len([r for r in sw.rows])
    listed = json.loads(subprocess.run(["prime-settings", "run", "list_shortcuts", "{}"], capture_output=True,
                                       text=True).stdout)["result"]["items"]
    assert total == len(listed) > 60, total
    passed(f"Keyboard shortcuts: all {total} in sections, each with its keys drawn as keycaps")
    capture(sw, "keyboard-shortcuts")
    sw.search.set_text("screenshot")
    settle(.3)
    shown_ = [html.unescape(r.get_title()) for r in sw.rows if r.get_visible()]
    assert shown_ and all("screenshot" in settings["search_text"](t + " " + r.item["section"])
                          for t, r in ((html.unescape(r.get_title()), r) for r in sw.rows if r.get_visible())), shown_
    assert not groups(sw.page)["Apps"].get_visible() and not sw.empty.get_visible()
    sw.search.set_text("super+e")
    settle(.3)
    assert "Files" in [html.unescape(r.get_title()) for r in sw.rows if r.get_visible()]
    sw.search.set_text("zzzz")
    settle(.3)
    assert sw.empty.get_visible() and not any(r.get_visible() for r in sw.rows)
    sw.search.set_text("")
    settle(.3)
    passed("search finds shortcuts by what they do or by their keys, and says so when nothing matches")

    # ── change one: press the new keys ───────────────────────────────────
    inhibits.clear()
    row("Files", sw.page).emit("activated")
    dlg = top()
    assert dlg is not sw
    press(dlg, "super+y")
    assert caps(dlg) == ["<Super>y"], caps(dlg)
    setb = next(w for w in walk(dlg) if isinstance(w, Gtk.Button) and w.get_label() == "Set")
    assert setb.get_sensitive() and inhibits and inhibits[0] == "pause"
    passed("the recorder takes a real Super+Y press, shows it as keycaps, and pauses the desktop's shortcuts meanwhile")
    capture(dlg, "keyboard-record")
    setb.emit("clicked")
    gone(dlg)
    assert inhibits[-1] == "resume", inhibits
    b = block()
    assert "unbind = SUPER, E" in b and "bindd = SUPER, Y, Files, exec, $files" in b, b
    assert b.index("unbind = SUPER, E") < b.index("bindd = SUPER, Y, Files, exec, $files")
    passed("Set: Hyprland gets 'unbind Super+E' and then 'bind Super+Y → Files'; the desktop's shortcuts are back on")
    assert caps(row("Files", sw.page)) == ["<Super>y"] and sub("Files", sw.page) == "Changed · usually Super+E"
    assert sub("Keyboard shortcuts").startswith("1 changed")
    passed("the list and the Keyboard page read the change back (1 changed, usually Super+E)")

    # Esc cancels, without changing anything
    before = block()
    row("Files", sw.page).emit("activated")
    dlg = top()
    press(dlg, "Escape")
    gone(dlg)
    assert block() == before and inhibits[-1] == "resume"
    passed("Esc cancels: nothing changes and the desktop's shortcuts are back on")

    # keys that something else has
    row("Files", sw.page).emit("activated")
    dlg = top()
    press(dlg, "super+b")
    note = next(w for w in walk(dlg) if isinstance(w, Gtk.Label) and "already does" in w.get_text())
    assert "Web browser" in note.get_text()
    rep = next(w for w in walk(dlg) if isinstance(w, Gtk.Button) and w.get_label() == "Replace")
    assert rep.has_css_class("destructive-action") and rep.get_sensitive()
    passed("Super+B: it says that's the Web browser's, and Set becomes a red Replace")
    capture(dlg, "keyboard-conflict")
    press(dlg, "super+l")
    assert any(isinstance(w, Gtk.Label) and "everyone needs" in w.get_text() for w in walk(dlg))
    assert not any(isinstance(w, Gtk.Button) and w.get_label() in ("Set", "Replace") and w.get_sensitive()
                   for w in walk(dlg))
    passed("Super+L is the lock screen: it can't be taken, and there's nothing to press")
    press(dlg, "ctrl+c")
    setb = next(w for w in walk(dlg) if isinstance(w, Gtk.Button) and w.get_label() == "Set")
    setb.emit("clicked")
    settle(.8)
    assert dlg.get_visible() and any(isinstance(w, Gtk.Label) and "belong to the app" in w.get_text()
                                     for w in walk(dlg))
    passed("Ctrl+C stays the app's (copy): the toolbox refuses, the reason shows, the recorder stays open")
    press(dlg, "super+b")
    rep = next(w for w in walk(dlg) if isinstance(w, Gtk.Button) and w.get_label() == "Replace")
    rep.emit("clicked")
    gone(dlg)
    b = block()
    assert "bindd = SUPER, B, Files, exec, $files" in b and "unbind = SUPER, B" in b
    assert not any(l.startswith("bind") and "prime-browser" in l for l in b), b
    assert sub("Web browser", sw.page).startswith("Off") and not caps(row("Web browser", sw.page))
    passed("Replace: Super+B is Files now and the Web browser has no shortcut (it says Off · usually Super+B)")

    # per-row reset brings it back, but not onto keys that are taken
    row("Web browser", sw.page).emit("activated")
    dlg = top()
    button(dlg, "Reset to Super+B").emit("clicked")
    settle(.8)
    assert dlg.get_visible() and any(isinstance(w, Gtk.Label) and "is now 'Files'" in w.get_text() for w in walk(dlg))
    press(dlg, "Escape"); gone(dlg)
    passed("Reset won't put the Web browser back on Super+B while Files has it — it says why")

    # turn off, and what can't be turned off
    row("Terminal", sw.page).emit("activated")        # the first one: Super+Enter
    dlg = top()
    button(dlg, "Turn off").emit("clicked")
    gone(dlg)
    assert sub("Terminal", sw.page).startswith("Off")
    term_unbind = [l for l in block() if l.startswith("unbind") and "Return" in l]
    assert term_unbind, block()
    passed("Turn off: the shortcut is unbound in Hyprland and the list says Off")
    row("Lock screen", sw.page).emit("activated")
    dlg = top()
    assert not has_button(dlg, "Turn off")
    press(dlg, "Escape"); gone(dlg)
    passed("Lock screen offers no Turn off: it can move to other keys but never go away")

    # Reset all
    button(next(w for w in walk(sw) if isinstance(w, Adw.HeaderBar)), "Reset all").emit("clicked")
    settle(.8)
    assert not [l for l in block() if l.startswith(("unbind", "bind"))], block()
    assert caps(row("Files", sw.page)) == ["<Super>e"] and caps(row("Web browser", sw.page)) == ["<Super>b"]
    assert not next(w for w in walk(sw) if isinstance(w, Gtk.Button) and w.get_label() == "Reset all").get_sensitive()
    passed("Reset all: every shortcut is back on its usual keys and Hyprland's block is empty again")
    sw.close()
    settle(.3)

    # ── your own shortcut ────────────────────────────────────────────────
    show()
    button(row("Add a shortcut"), "Add…").emit("clicked")
    ad = top()
    kinds = ad.kind.get_model()
    ad.kind.set_selected([kinds.get_string(i) for i in range(kinds.get_n_items())].index("Open a Prime tool"))
    settle(.2)
    tm = ad.target.get_model()
    ad.target.set_selected([tm.get_string(i) for i in range(tm.get_n_items())].index("Desktop health check"))
    addb = next(w for w in walk(ad) if isinstance(w, Gtk.Button) and w.get_label() == "Add")
    assert not addb.get_sensitive()
    inhibits.clear()
    ad.toggle_rec()
    press(ad, "super+alt+k")
    assert caps(ad) == ["<Super><Alt>k"] and addb.get_sensitive() and inhibits == ["pause", "resume"], (caps(ad), inhibits)
    passed("Add a shortcut: pick a Prime tool from a list, press Record, press the keys")
    capture(ad, "keyboard-add-shortcut")
    addb.emit("clicked")
    gone(ad)
    assert {"mods": "SUPER ALT", "key": "K", "description": "Desktop health check",
            "dispatch": "exec, $bin/prime-doctor"} in state()["shortcuts"]
    assert "bindd = SUPER ALT, K, Desktop health check, exec, $bin/prime-doctor" in block(), block()
    show()
    assert caps(row("Desktop health check", groups()["Your shortcuts"])) == ["<Super><Alt>k"]
    passed("it's saved, bound in Hyprland, and listed under Your shortcuts")
    capture(win, "keyboard-page-custom")

    row("Desktop health check", groups()["Your shortcuts"]).emit("activated")
    dlg = top()
    press(dlg, "super+alt+j")
    button(dlg, "Set").emit("clicked")
    gone(dlg)
    b = block()
    assert "bindd = SUPER ALT, J, Desktop health check, exec, $bin/prime-doctor" in b and \
        not any("SUPER ALT, K" in l for l in b), b
    passed("your own shortcut moves to new keys the same way")
    show()
    row("Desktop health check", groups()["Your shortcuts"]).emit("activated")
    dlg = top()
    button(dlg, "Remove").emit("clicked")
    gone(dlg)
    assert not state()["shortcuts"] and not any("prime-doctor" in l for l in block())
    show()
    assert "Desktop health check" not in rows(groups()["Your shortcuts"])
    passed("Remove takes it away again")

    # ── search from the window ───────────────────────────────────────────
    for query, title in (("rebind", "Keyboard shortcuts"), ("custom shortcut", "Add a shortcut"),
                         ("add layout", "Add a layout")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()
    assert not (home / "leak.log").exists(), (home / "leak.log").read_text()
    passed("Hyprland on this machine was never asked to change anything")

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

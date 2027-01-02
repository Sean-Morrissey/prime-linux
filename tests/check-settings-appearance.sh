#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Appearance in Settings, used for real in Xvfb. Every pick applies at once and is
# read back where the desktop reads it: the mode (the resolved theme), the accent
# (the theme Hyprland sources), the wallpaper (hyprpaper's config), the window
# layout, style, fine-tune sliders and effects (the Prime block in hyprland.conf),
# and rules for one app chosen by name from a menu of made-up apps. Undo in each
# toast puts the previous look back; Reset brings Prime's own; search lands on
# tiles and on rows inside Fine-tune. Nothing on this desktop changes.
# Real Hyprland: tests/vm/pages/hyprland.sh.
#   bash tests/check-settings-appearance.sh [screenshot-dir]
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
stub hyprctl 'case "$*" in
  version*) echo "{\"tag\":\"v0.56.0\"}" ;;            # a read: which workspaces module works
  *) echo "hyprctl $*" >> "$HOME/leak.log" ;;              # anything else would be a change
esac'
stub systemctl 'echo "systemctl $*" >> "$HOME/leak.log"'
# three made-up apps: the only ones the rule picker can offer
mkdir -p "$tmp/share/applications"
for a in "calculator:Calculator:accessories-calculator" "notes:Notes:accessories-text-editor" "term:Terminal:utilities-terminal"; do
    IFS=: read -r id name icon <<<"$a"
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nIcon=%s\n' "$name" "$icon" > "$tmp/share/applications/fixture.$id.desktop"
done
# everything else from /usr/share (icons, schemas, image loaders…), but not its app list
for d in /usr/share/*; do [ "${d##*/}" = applications ] || ln -s "$d" "$tmp/share/${d##*/}"; done
cp layer/wallpapers/prime-dune.jpg "$tmp/my-photo.jpg"
echo "not a picture" > "$tmp/notes.txt"

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 TZ=UTC XDG_DATA_DIRS="$tmp/share" XDG_DATA_HOME="$tmp/share" \
    timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1400x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, json, os, re, runpy, subprocess, sys, time, traceback
faulthandler.dump_traceback_later(220, exit=True)
from datetime import datetime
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

launched = []
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeAppearanceUI")
settings["gui"].__globals__["launch"] = lambda *a: launched.append(list(a))

def audit(win):
    win.set_default_size(1080, 1100)
    toasts, toast_objs = [], []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), real_toast(text))[1]
    real_add = win.toasts.add_toast
    win.toasts.add_toast = lambda t: (toast_objs.append(t), real_add(t))[1]
    G = settings["gui"].__globals__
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
    def groups(root=None):
        return {html.unescape(w.get_title()): w for w in walk(root or page())
                if isinstance(w, Adw.PreferencesGroup) and w.get_title()}
    def show():
        win.show("appearance")
        settle(.4)
    def tiles(title):
        return next(w for w in walk(groups()[title]) if isinstance(w, Gtk.FlowBox))
    def chosen(fb):
        return [c.prime_value for c in fb.get_selected_children()]
    def click(fb, value):
        c = fb.prime_children[value]
        fb.select_child(c)
        fb.emit("child-activated", c)
        settle(.2)
    def theme_var(name):
        m = re.search(rf"^\${name} = (.*)$", (home / ".config/prime/theme/hyprland.conf").read_text(), re.M)
        return m.group(1).strip() if m else None
    def mode():
        return json.loads((home / ".config/prime/theme/resolved.json").read_text())["mode"]
    def wallpaper():
        return (home / ".config/prime/theme/hyprpaper.conf").read_text()
    def block():
        t = (home / ".config/hypr/hyprland.conf").read_text()
        m = re.search(r">>> Prime settings >>>(.*?)<<< Prime settings", t, re.S)
        return m.group(1) if m else ""
    def opt(path):
        """section:key from the Prime block, e.g. decoration:rounding"""
        where, out = [], {}
        for l in block().splitlines():
            l = l.strip()
            if l.endswith("{"):
                where.append(l[:-1].strip())
            elif l == "}":
                where.pop()
            elif "=" in l and not l.startswith("#") and where:
                k, v = (x.strip() for x in l.split("=", 1))
                out[":".join(where + [k])] = v
        return out.get(path)
    def undo_last():
        t = toast_objs[-1]
        assert t.get_button_label() == "Undo", t.get_title()
        t.emit("button-clicked")
    def last_toast():
        return html.unescape(toast_objs[-1].get_title()) if toast_objs else ""

    # ── what's there ─────────────────────────────────────────────────────
    G["prime_tokens"].generate_all()
    show()
    # Exercise the real preview pipe and the modal dialog. No desktop services
    # are reachable from this test session.
    def press(widget, label):
        next(w for w in walk(widget) if isinstance(w, Gtk.Button) and w.get_label() == label).emit("clicked")

    def saved_profile():
        return json.loads(subprocess.check_output(["prime-settings", "profile", "current"]))

    original = saved_profile()
    for response in ("cancel", "keep"):
        press(row("Desktop profiles"), "Browse")
        wait(lambda: win.get_visible_dialog() is not None)
        browser = win.get_visible_dialog()
        assert browser.get_title() == "Desktop profiles"
        settle()
        if response == "cancel":
            capture(win, "profiles")
        press(row("Dusk", browser), "Preview")
        wait(lambda: isinstance(win.get_visible_dialog(), Adw.AlertDialog), 15)
        prompt = win.get_visible_dialog()
        assert prompt.get_heading() == "Keep this desktop?"
        assert state()["bar_layout"] == "workspaces"
        assert G["prime_tokens"].load_tokens()["adaptive"]
        prompt.set_close_response(response)
        prompt.close()
        wait(lambda: not win.profile_busy, 15)
        settle()
        if response == "keep":
            assert saved_profile()["layout"] == "workspaces"
            press(row("Previous desktop"), "Restore")
            wait(lambda: state().get("bar_layout", "classic") == "classic"
                 and not (home / ".config/prime/profile-previous.json").exists(), 15)
            settle()
        assert saved_profile() == original
    passed("The gallery previews the Dusk profile and its layout, reverts, keeps and restores it")
    for want in (True, False):
        row("Adaptive colours").set_active(want)
        wait(lambda: G["prime_tokens"].load_tokens()["adaptive"] is want)
        settle(.8)
    passed("Adaptive colours switch on and off without losing the manual accent")
    show()
    names = list(groups())
    assert names[:4] == ["Appearance", "Wallpaper", "Window layout", "Window style"] and \
        names[4:] == ["Effects", "Rules for one app", "Advanced"], names
    m = tiles("Appearance")
    assert list(m.prime_children) == ["dark", "light", "high-contrast"] and chosen(m) == ["dark"] and mode() == "dark"
    acc = row("Accent colour")
    sw = acc.prime_swatches
    assert sub("Accent colour") == "Sapphire" and [c.prime_value for c in sw.get_selected_children()] == ["60a5fa"]
    assert len(list(walk(sw))) and sum(1 for w in walk(sw) if isinstance(w, Gtk.FlowBoxChild)) == 9
    wp = tiles("Wallpaper")
    labels = [html.unescape(c.get_child().get_last_child().get_label()) for c in wp.prime_children.values()]
    assert labels == ["Tide", "Aurora", "Dusk", "Dune", "Ember", "Graphite", "Emblem", "Add a picture…"], labels
    assert os.path.basename(chosen(wp)[0]) == "prime-tide.jpg" and "prime-tide.jpg" in wallpaper()
    assert chosen(tiles("Window layout")) == ["tidy"] and chosen(tiles("Window style")) == ["standard"]
    fine = next(w for w in walk(page()) if isinstance(w, Adw.ExpanderRow))
    assert not fine.get_expanded()
    assert ["Inner window gaps", "Outer screen gaps", "Corner rounding", "Border thickness", "Blur strength"] == \
        [t for t in rows(fine) if t != "Fine-tune"]
    passed("tiles for the mode, colour dots for the accent, a wallpaper grid, layout and style tiles, "
           "spacing under Fine-tune — each one showing what is set now")
    capture(win, "appearance-page")

    # ── mode, at once, with Undo ─────────────────────────────────────────
    click(m, "light")
    wait(lambda: mode() == "light", 20)
    wait(lambda: last_toast() == "Appearance: Light", 5)
    passed("Light: the theme is light at once; the toast says so and offers Undo")
    undo_last()
    wait(lambda: mode() == "dark", 20)
    passed("Undo: back to dark")
    click(tiles("Appearance"), "high-contrast")
    wait(lambda: mode() == "high-contrast", 20)
    show(); assert chosen(tiles("Appearance")) == ["high-contrast"]
    click(tiles("Appearance"), "dark"); wait(lambda: mode() == "dark", 20)
    passed("High contrast and back; the page reads the mode it is in")

    # ── accent ───────────────────────────────────────────────────────────
    show()
    sw = row("Accent colour").prime_swatches
    c = next(c for c in sw.get_selected_children())
    em = next(ch for ch in walk(sw) if isinstance(ch, Gtk.FlowBoxChild) and ch.prime_value == "34d399")
    sw.select_child(em); sw.emit("child-activated", em)
    wait(lambda: theme_var("accent") == "rgb(34d399)", 20)
    wait(lambda: last_toast() == "Accent colour: Emerald", 5)
    assert sub("Accent colour") == "Emerald"
    passed("Emerald: the accent Hyprland and the bar use is 34d399 at once, and the row names it")
    undo_last()
    wait(lambda: theme_var("accent") == "rgb(60a5fa)", 20)
    passed("Undo: Sapphire again")

    class FakeColors:
        def __init__(self, **kw): pass
        def choose_rgba(self, parent, start, cancel, cb):
            assert start.to_string() in ("rgb(96,165,250)",), start.to_string()
            GLib.idle_add(lambda: cb(self, None) and False)
        def choose_rgba_finish(self, res):
            c = Gdk.RGBA(); c.parse("#c0ffee"); return c
    from gi.repository import Gdk
    real_dialog = Gtk.ColorDialog
    Gtk.ColorDialog = FakeColors
    show()
    sw = row("Accent colour").prime_swatches
    pick = next(ch for ch in walk(sw) if isinstance(ch, Gtk.FlowBoxChild) and ch.prime_value == "")
    sw.select_child(pick); sw.emit("child-activated", pick)
    wait(lambda: theme_var("accent") == "rgb(c0ffee)", 20)
    Gtk.ColorDialog = real_dialog
    settle(.5); show()
    assert sub("Accent colour") == "Custom · #c0ffee"
    assert [c.prime_value for c in row("Accent colour").prime_swatches.get_selected_children()] == ["c0ffee"]
    passed("any colour: the colour picker's choice (#c0ffee) is the accent, shown as its own dot, chosen")

    # ── wallpaper ────────────────────────────────────────────────────────
    wp = tiles("Wallpaper")
    aurora = next(v for v in wp.prime_children if v.endswith("prime-aurora.jpg"))
    click(wp, aurora)
    wait(lambda: "prime-aurora.jpg" in wallpaper(), 20)
    wait(lambda: last_toast() == "Wallpaper: Aurora", 5)
    passed("Aurora: hyprpaper is given it at once")
    undo_last()
    wait(lambda: "prime-tide.jpg" in wallpaper(), 20)
    passed("Undo: Tide again")
    class FakeFiles:
        """The file picker, answering with the file this test chose."""
        answer = None
        def __init__(self, **kw): pass
        def open(self, parent, cancel, cb):
            GLib.idle_add(lambda: cb(self, None) and False)
        def open_finish(self, res):
            return Gio.File.new_for_path(FakeFiles.answer)
    from gi.repository import Gio
    real_files = Gtk.FileDialog
    Gtk.FileDialog = FakeFiles
    FakeFiles.answer = str(home / "notes.txt")
    click(tiles("Wallpaper"), "")
    wait(lambda: "That file isn't a picture Prime can show" in toasts, 5)
    assert "prime-tide.jpg" in wallpaper()
    FakeFiles.answer = str(home / "my-photo.jpg")
    click(tiles("Wallpaper"), "")
    wait(lambda: "my-photo.jpg" in wallpaper(), 20)
    Gtk.FileDialog = real_files
    settle(2); show()
    wp = tiles("Wallpaper")
    assert os.path.basename(chosen(wp)[0]) == "my-photo.jpg" and list(wp.prime_children)[0].endswith("my-photo.jpg")
    passed("Add a picture…: a text file is refused, a photo becomes the wallpaper and leads the grid, chosen")
    import shutil
    # the wallpaper saved from another copy of Prime (an older install, Welcome's own copy):
    # it's that shipped wallpaper, not a second "prime-tide" tile next to Tide
    other = home / "elsewhere/wallpapers"
    other.mkdir(parents=True)
    shutil.copy("layer/wallpapers/prime-tide.jpg", other / "prime-tide.jpg")
    subprocess.run(["prime-theme", "--set-wall", str(other / "prime-tide.jpg")], check=True, capture_output=True)
    wait(lambda: "elsewhere" in wallpaper(), 20)
    settle(1); show()
    wp = tiles("Wallpaper")
    labels = [html.unescape(c.get_child().get_last_child().get_label()) for c in wp.prime_children.values()]
    assert labels.count("Tide") == 1 and "prime-tide" not in labels, labels
    assert [os.path.basename(v) for v in chosen(wp)] == ["prime-tide.jpg"] and "Tide" == labels[0], (chosen(wp), labels)
    passed("the same wallpaper saved from another copy of Prime: one Tide tile, chosen — no 'prime-tide' duplicate")
    capture(win, "appearance-changed")

    # ── windows ──────────────────────────────────────────────────────────
    free_rule = "windowrule = float on, match:class .*"
    theme = lambda: (home / ".config/prime/theme/hyprland.conf").read_text()
    assert free_rule not in theme()                       # side by side is the default
    click(tiles("Window layout"), "free")
    assert free_rule in theme() and G["managed_state"]()["settings"]["window_layout"] == "free"
    click(tiles("Window layout"), "tidy")
    assert free_rule not in theme() and G["managed_state"]()["settings"]["window_layout"] == "tidy"
    click(tiles("Window layout"), "free")
    assert free_rule in theme()
    passed("Side by side (the default) has no float-everything rule; Free adds it, side by side drops it again")
    click(tiles("Window style"), "compact")
    settle(.5)
    assert (opt("general:gaps_in"), opt("decoration:rounding")) == ("3", "10"), block()
    passed("Compact: gaps 3, corners 10 in the block")
    undo_last(); settle(.5)
    show()
    assert opt("general:gaps_in") is None and opt("decoration:rounding") is None, block()
    assert chosen(tiles("Window style")) == ["standard"]
    passed("Undo: back to Standard (the block leaves gaps and corners to the shipped look again)")
    fine = next(w for w in walk(page()) if isinstance(w, Adw.ExpanderRow))
    fine.set_expanded(True); settle(.3)
    for title, val, path in (("Corner rounding", 6, "decoration:rounding"), ("Border thickness", 3, "general:border_size"),
                             ("Outer screen gaps", 20, "general:gaps_out"), ("Blur strength", 10, "decoration:blur:size")):
        sc = next(w for w in walk(row(title)) if isinstance(w, Gtk.Scale))
        sc.get_adjustment().set_value(val); settle(.8)
        assert opt(path) == str(val), (title, opt(path))
    passed("Fine-tune sliders reach the block: rounding 6, border 3, outer gaps 20, blur 10")
    for title, path, on, off in (("Frosted blur", "decoration:blur:enabled", "true", "false"),
                                 ("Animations", "animations:enabled", "true", "false"),
                                 ("Focus follows mouse", "input:follow_mouse", "1", "0")):
        r = row(title); start = r.get_active()
        r.set_active(not start); settle(.3)
        assert opt(path) == (on if not start else off), (title, opt(path))
        r.set_active(start); settle(.3)
        assert opt(path) == (on if start else off), (title, opt(path))
    passed("Frosted blur, Animations and Focus follows mouse each switch the block both ways")

    # ── a rule for one app ───────────────────────────────────────────────
    show()
    assert "No app rules yet" in rows()
    next(w for w in walk(row("Add a rule for an app")) if isinstance(w, Gtk.Button)).emit("clicked")
    settle(.5)
    dlg = next(w for w in Gtk.Window.list_toplevels() if isinstance(w, Adw.Window) and w.get_title() == "Rule for an app")
    apps = [html.unescape(r.get_title()) for r in walk(dlg) if isinstance(r, Adw.ActionRow) and hasattr(r, "prime_app")]
    assert apps == ["Calculator", "Notes", "Terminal"], apps
    entry = next(w for w in walk(dlg) if isinstance(w, Gtk.SearchEntry))
    entry.set_text("calc"); settle(.4)
    vis = [html.unescape(r.get_title()) for r in walk(dlg) if isinstance(r, Adw.ActionRow) and hasattr(r, "prime_app")
           and r.get_child_visible()]
    assert vis == ["Calculator"], vis
    passed("Add…: apps by name and icon, from the menu; typing 'calc' leaves Calculator")
    capture(dlg, "appearance-rule-apps")
    calc = next(r for r in walk(dlg) if isinstance(r, Adw.ActionRow) and hasattr(r, "prime_app") and r.prime_app[1] == "Calculator")
    calc.get_parent().emit("row-activated", calc); settle(.6)
    opts = {html.unescape(w.get_title()): w for w in walk(dlg) if isinstance(w, Adw.PreferencesRow)}
    opts["Open"].set_selected(1); opts["In the middle of the screen"].set_active(True)
    opts["Workspace"].set_selected(3); opts["Opacity"].set_value(90)
    settle(.3)
    capture(dlg, "appearance-rule-options")
    next(w for w in walk(dlg) if isinstance(w, Gtk.Button) and w.get_label() == "Save").emit("clicked")
    settle(.6)
    for line in ("windowrule = float on, match:class fixture.calculator", "windowrule = center on, match:class fixture.calculator",
                 "windowrule = workspace 3, match:class fixture.calculator",
                 "windowrule = opacity 0.90 0.90, match:class fixture.calculator"):
        assert line in block(), (line, block())
    show()
    assert sub("Calculator") == "Floats · In the middle · Opens on workspace 3 · 90% opaque", sub("Calculator")
    passed("Calculator: floating, in the middle, workspace 3, 90% — four rules for its class in the block; "
           "the page names the app and says what the rule does")
    next(w for w in walk(row("Calculator")) if isinstance(w, Gtk.Button) and w.get_label() == "Change…").emit("clicked")
    settle(.6)
    dlg2 = [w for w in Gtk.Window.list_toplevels() if isinstance(w, Adw.Window) and w.get_title() == "Rule for an app"
            and w is not dlg and w.get_visible()][-1]
    o2 = {html.unescape(w.get_title()): w for w in walk(dlg2) if isinstance(w, Adw.PreferencesRow)}
    assert (o2["Open"].get_selected(), o2["In the middle of the screen"].get_active(), o2["Workspace"].get_selected(),
            o2["Opacity"].get_value()) == (1, True, 3, 90)
    o2["Workspace"].set_selected(0); o2["Opacity"].set_value(100)
    next(w for w in walk(dlg2) if isinstance(w, Gtk.Button) and w.get_label() == "Save").emit("clicked")
    settle(.6)
    assert "workspace 3" not in block() and "opacity" not in block() and "float on, match:class fixture.calculator" in block()
    show()
    assert sub("Calculator") == "Floats · In the middle"
    passed("Change…: opens with the rule as it is; dropping the workspace and opacity leaves floating and centred")
    next(w for w in walk(row("Calculator")) if isinstance(w, Gtk.Button) and w.get_label() == "Remove").emit("clicked")
    settle(.5)
    assert "fixture.calculator" not in block() and "No app rules yet" in rows()
    undo_last(); settle(.5); show()
    assert "Calculator" in rows() and "fixture.calculator" in block()
    passed("Remove takes the rule away; Undo brings it back")
    # an app that isn't in the menu: by its window class
    next(w for w in walk(row("Add a rule for an app")) if isinstance(w, Gtk.Button)).emit("clicked")
    settle(.5)
    dlg3 = [w for w in Gtk.Window.list_toplevels() if isinstance(w, Adw.Window) and w.get_title() == "Rule for an app"
            and w.get_visible()][-1]
    other = next(w for w in walk(dlg3) if isinstance(w, Adw.EntryRow))
    other.set_text("steam"); other.emit("apply"); settle(.6)
    o3 = {html.unescape(w.get_title()): w for w in walk(dlg3) if isinstance(w, Adw.PreferencesRow)}
    o3["On every workspace"].set_active(True)
    next(w for w in walk(dlg3) if isinstance(w, Gtk.Button) and w.get_label() == "Save").emit("clicked")
    settle(.6)
    assert "windowrule = pin on, match:class steam" in block()
    passed("an app that isn't in the menu, by its window class (steam): kept on every workspace")
    next(w for w in walk(row("Add a rule for an app")) if isinstance(w, Gtk.Button)).emit("clicked"); settle(.5)
    dlg4 = [w for w in Gtk.Window.list_toplevels() if isinstance(w, Adw.Window) and w.get_title() == "Rule for an app"
            and w.get_visible()][-1]
    other = next(w for w in walk(dlg4) if isinstance(w, Adw.EntryRow))
    other.set_text("bad,class"); other.emit("apply"); settle(.6)
    next(w for w in walk(dlg4) if isinstance(w, Gtk.Button) and w.get_label() == "Save").emit("clicked"); settle(.5)
    assert dlg4.get_visible() and any("valid app class" in t for t in toasts) and "bad,class" not in block()
    dlg4.close()
    passed("a class with a comma is refused and the dialog stays open")

    # ── advanced ─────────────────────────────────────────────────────────
    launched.clear()
    next(w for w in walk(row("Edit the window & keyboard settings file")) if isinstance(w, Gtk.Button)).emit("clicked")
    next(w for w in walk(row("Preview the screen saver")) if isinstance(w, Gtk.Button)).emit("clicked")
    ed = launched[0]
    assert ed[1] == str(home / ".config/hypr/hyprland.conf") and launched[1] == ["prime-screensaver"], launched
    real_has = G["has"]
    G["has"] = lambda c: False if c in ("gnome-text-editor", "mousepad", "kate", "gedit") else real_has(c)
    show(); launched.clear()
    next(w for w in walk(row("Edit the window & keyboard settings file")) if isinstance(w, Gtk.Button)).emit("clicked")
    G["has"] = real_has
    assert launched[0][0] == "xdg-open", launched
    passed(f"Edit opens the settings file in {ed[0]} (with no editor installed, in whatever opens text files); "
           "Preview starts the screen saver")

    # ── reset, and its undo ──────────────────────────────────────────────
    subprocess.run(["prime-theme", "--studio-apply", str(Path("layer/wallpapers/prime-ember.jpg").resolve()), "f472b6",
                    "default", "light", "standard"], check=True, capture_output=True)
    settle(.3)
    saved = lambda k: re.search(rf"^{k}=(.*)$", (home / ".config/prime/theme.conf").read_text(), re.M).group(1)
    assert saved("ACCENT") == "f472b6" and "prime-ember.jpg" in wallpaper() and mode() == "light"
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "appearance"})
    assert ok_, msg
    settle(.5)
    assert theme_var("accent") == "rgb(60a5fa)" and "prime-tide.jpg" in wallpaper() and mode() == "dark"
    assert opt("decoration:rounding") is None and opt("general:gaps_out") is None
    show()
    assert sub("Accent colour") == "Sapphire" and chosen(tiles("Window style")) == ["standard"]
    passed("Reset: Sapphire, Tide, dark and the standard windows again — the page reads it so")
    ok_, msg = settings["toolbox"]("undo_last", {})
    assert ok_, msg
    settle(.5)
    assert saved("ACCENT") == "f472b6" and "prime-ember.jpg" in wallpaper() and mode() == "light", \
        (saved("ACCENT"), wallpaper()[-60:], mode())
    passed("Undo after reset brings back what reset replaced: the pink accent, Ember and light mode")
    import shutil as _sh
    mine = home / "Pictures/beach, 2026.jpg"               # a name Studio itself wouldn't take
    mine.parent.mkdir(parents=True, exist_ok=True)
    _sh.copy(Path("layer/wallpapers/prime-ember.jpg"), mine)
    for args in (["--set-wall", str(mine)], ["--set-density", "compact"], ["--set-text", "large"], ["--set-motion", "on"]):
        subprocess.run(["prime-theme", *args], check=True, capture_output=True)
    settle(.3)
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "all"})
    assert ok_, msg
    settle(.5)
    assert __import__("shlex").split(saved("WALL"))[0].endswith("prime-tide.jpg"), saved("WALL")
    ok_, msg = settings["toolbox"]("undo_last", {})
    assert ok_ and "Not everything" not in msg, msg
    settle(.5)
    assert __import__("shlex").split(saved("WALL"))[0].endswith("beach, 2026.jpg") and saved("DENSITY") == "compact", \
        (saved("WALL"), saved("DENSITY"))
    assert saved("TEXT") == "large" and saved("REDUCE_MOTION") == "1", (saved("TEXT"), saved("REDUCE_MOTION"))
    passed("Undo after resetting everything: your own wallpaper (a comma in its name), compact windows, large text "
           "and reduced motion all come back")
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "all"})
    assert ok_, msg
    settle(.3)
    ok_, msg = settings["toolbox"]("undo_last", {})          # back to the photo…
    settle(.3)
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "appearance"})
    settle(.3)
    mine.unlink()                                          # …which is then gone (an unplugged drive)
    ok_, msg = settings["toolbox"]("undo_last", {})
    assert ok_ and "Not everything came back" in msg and "beach, 2026.jpg isn't there any more" in msg, msg
    passed("the wallpaper is gone by the time of Undo: it says so, instead of quietly showing another")
    ps = runpy.run_path("layer/bin/prime-settings", run_name="PrimeSettingsUndo")
    restore = ps["_restore_theme"]
    real_run = restore.__globals__["run"]
    for fails, live_ in ((["--apply"], False), (["hyprctl", "reload"], True)):
        def run_(cmd, *a, **k):
            if list(cmd[-len(fails):]) == fails if fails[0] == "--apply" else list(cmd[:2]) == fails:
                return subprocess.CompletedProcess(cmd, 1, "", "")
            return real_run(cmd, *a, **k)
        restore.__globals__["run"], restore.__globals__["live"] = run_, (lambda v=live_: v)
        missed = restore(ps["_theme_conf"]())
        assert any("showing it on screen" in m for m in missed), (fails, missed)
    restore.__globals__["run"] = real_run
    passed("Undo whose regeneration or Hyprland reload fails names it: saved, but not on screen yet")
    for args in (["--set-density", "standard"], ["--set-text", "default"], ["--set-motion", "off"]):
        subprocess.run(["prime-theme", *args], check=True, capture_output=True)
    ok_, msg = settings["toolbox"]("reset_settings", {"section": "appearance"})
    assert ok_, msg
    settle(.5)

    # ── changed from elsewhere: the page follows, in place ───────────────
    show()
    before = page()
    sc = next(w for w in walk(before) if isinstance(w, Gtk.ScrolledWindow)).get_vadjustment()
    sc.set_value(300); settle(.3)
    subprocess.run(["prime-theme", "--studio-apply", str(Path("layer/wallpapers/prime-dusk.jpg").resolve()), "c084fc",
                    "default"], check=True, capture_output=True)
    wait(lambda: sub("Accent colour") == "Amethyst", 10)
    assert page() is before and abs(sc.get_value() - 300) < 1, sc.get_value()
    assert os.path.basename(chosen(tiles("Wallpaper"))[0]) == "prime-dusk.jpg"
    assert [c.prime_value for c in row("Accent colour").prime_swatches.get_selected_children()] == ["c084fc"]
    passed("changed from elsewhere (prime-theme in a terminal): Amethyst and Dusk are chosen on the open page, "
           "which stays where it was scrolled")
    settings["toolbox"]("reset_settings", {"section": "appearance"})

    # ── search ───────────────────────────────────────────────────────────
    for query, title in (("dark mode", "Appearance"), ("desktop background", "Wallpaper"),
                         ("highlight colour", "Accent colour"), ("round corners", "Corner rounding"),
                         ("always float", "Rules for one app"), ("tiling", "Window layout")):
        win.search.set_text(query)
        win.search.emit("activate")
        settle(.3)
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        if title == "Corner rounding":
            assert next(w for w in walk(page()) if isinstance(w, Adw.ExpanderRow)).get_expanded()
        passed(f"search for {query!r} finds {title!r}" + (" (Fine-tune opens to show it)" if title == "Corner rounding" else ""))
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

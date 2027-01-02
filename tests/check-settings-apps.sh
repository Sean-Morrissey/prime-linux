#!/usr/bin/env bash
# Apps in Settings, clicked for real in Xvfb with a private set of made-up apps.
# Every result is read back by something other than Settings: xdg-mime and gio
# (which really launch the chosen app), and systemd's own xdg-autostart generator —
# the thing the uwsm session runs at sign-in to decide what opens.
#   bash tests/check-settings-apps.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
gen=/usr/lib/systemd/user-generators/systemd-xdg-autostart-generator
[ -x "$gen" ] || gen=/lib/systemd/user-generators/systemd-xdg-autostart-generator
[ -x "$gen" ] || { echo "SKIP: systemd's xdg-autostart generator is not installed"; exit 0; }
tmp=$(mktemp -d)
# The private bus can exit a little before GVfs releases its mount.
cleanup() {
    rm -rf --one-file-system "$tmp" 2>/dev/null || { sleep 1; rm -rf --one-file-system "$tmp"; }
}
trap cleanup EXIT
mkdir -p "$tmp"/{run,share/applications,cfg,xdg,bin,sys} && chmod 700 "$tmp/run"
# The computer's icons, file types and schemas, but none of its apps: the only apps
# this test can see are the made-up ones below.
for d in icons mime glib-2.0 themes; do [ -e "/usr/share/$d" ] && ln -s "/usr/share/$d" "$tmp/sys/$d"; done

app() {  # id name mimes categories
    cat > "$tmp/bin/$1" <<EOF
#!/bin/sh
echo "$1 \$*" >> "$tmp/opened"
EOF
    chmod +x "$tmp/bin/$1"
    printf '[Desktop Entry]\nType=Application\nName=%s\nComment=A made-up app for tests\nExec=%s %%U\nTryExec=%s\nMimeType=%s\nCategories=%s\nIcon=application-x-executable\n' \
        "$2" "$tmp/bin/$1" "$tmp/bin/$1" "$3" "$4" > "$tmp/share/applications/$1.desktop"
}
app browser-a "Browser Alpha" "x-scheme-handler/https;x-scheme-handler/http;text/html;application/xhtml+xml;application/pdf;" "Network;WebBrowser;"
app browser-b "Browser Beta"  "x-scheme-handler/https;x-scheme-handler/http;text/html;application/xhtml+xml;" "Network;WebBrowser;"
app mail-example "Mail Example" "x-scheme-handler/mailto;" "Network;Email;"
app mail-other "Mail Other" "x-scheme-handler/mailto;" "Network;Email;"
app files-example "Files Example" "inode/directory;" "System;FileManager;"
app text-example "Text Example" "text/plain;" "Utility;TextEditor;"
app viewer-example "Viewer Example" "image/png;image/jpeg;image/gif;image/webp;application/pdf;" "Graphics;Viewer;"
app player-example "Player Example" "audio/mpeg;audio/flac;audio/ogg;audio/x-wav;video/mp4;video/x-matroska;video/webm;" "AudioVideo;Player;"
app office-a "Office Alpha" "application/zip;application/x-tar;application/vnd.openxmlformats-officedocument.wordprocessingml.document;application/vnd.oasis.opendocument.text;" "Office;"
app office-b "Office Beta" "application/zip;application/vnd.openxmlformats-officedocument.wordprocessingml.document;" "Office;"
app term-a "Terminal Alpha" "" "System;TerminalEmulator;"
app term-b "Terminal Beta" "" "System;TerminalEmulator;"
# An app at login that has since been uninstalled.
mkdir -p "$tmp/cfg/autostart"
printf '[Desktop Entry]\nType=Application\nName=Old Sync Tool\nExec=/nonexistent/old-sync\nTryExec=/nonexistent/old-sync\n' \
    > "$tmp/cfg/autostart/old-sync.desktop"
update-desktop-database "$tmp/share/applications" 2>/dev/null || true
printf '%%PDF-1.4\n%%%%EOF\n' > "$tmp/sample.pdf"

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$tmp/run" \
    XDG_DATA_HOME="$tmp/share" XDG_DATA_DIRS="$tmp/share:$tmp/sys" XDG_CONFIG_HOME="$tmp/cfg" \
    XDG_CONFIG_DIRS="$tmp/xdg" XDG_CURRENT_DESKTOP=Hyprland PRIME_TEST_TMP="$tmp" PRIME_GEN="$gen" PRIME_DETECT="gpu:discrete" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 200 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import html, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, Gtk, GLib

tmp = Path(os.environ["PRIME_TEST_TMP"])
save_dir = Path(sys.argv[1]) if sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0
OURS = {"browser-a", "browser-b", "mail-example", "files-example", "text-example", "viewer-example",
        "player-example", "term-a", "term-b", "mail-other"}

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

def xdg_default(mime):
    return subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True).stdout.strip()

def opened():
    try:
        return (tmp / "opened").read_text()
    except OSError:
        return ""

def gio_open(target):
    before = opened()
    subprocess.run(["gio", "open", target], capture_output=True, timeout=20)
    end = time.monotonic() + 8
    while opened() == before and time.monotonic() < end:
        time.sleep(.1)
    return opened()[len(before):].strip()

def at_login():
    """What systemd would start at sign-in, from the autostart folder Settings edits."""
    out = tmp / "gen"
    subprocess.run(["rm", "-rf", str(out)])
    out.mkdir()
    subprocess.run([os.environ["PRIME_GEN"], str(out), str(out), str(out)], check=True, capture_output=True)
    wants = out / "xdg-desktop-autostart.target.wants"
    return sorted(p.name for p in wants.iterdir()) if wants.exists() else []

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

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeAppsUI")

def audit(win):
    win.set_default_size(1080, 1150)
    page = lambda: win.content_view.get_content()
    def rows(root=None):
        found = {}
        for w in walk(root or page()):
            if isinstance(w, Adw.PreferencesRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def show():
        win.show("apps")
        settle(.2)
    def pick(row, name):
        model = row.get_model()
        labels = [model.get_string(i) for i in range(model.get_n_items())]
        assert name in labels, (name, labels)
        row.set_selected(labels.index(name))
        settle(.2)
    def label_of(row):
        i = row.get_selected()
        return row.get_model().get_string(i) if i != Gtk.INVALID_LIST_POSITION else None
    def our(labels):
        return [l for l in labels if l in {"Browser Alpha", "Browser Beta", "Mail Example", "Mail Other", "Files Example",
                                           "Text Example", "Viewer Example", "Player Example",
                                           "Terminal Alpha", "Terminal Beta"}]

    # ── default apps ─────────────────────────────────────────────────────
    show()
    r = rows()
    for kind in ("Web browser", "Email", "Files", "Text files", "Pictures", "Music", "Videos", "PDFs", "Terminal", "Documents", "Spreadsheets", "Presentations", "Archives", "Calendar"):
        assert kind in r, (kind, sorted(r))
    passed("a row for every kind of thing: links, mail, folders, text, pictures, music, videos, PDFs, terminal")
    # what fits this computer (PRIME_DETECT above: a graphics card), above Getting apps
    groups = [html.unescape(w.get_title()) for w in walk(page()) if isinstance(w, Adw.PreferencesGroup)]
    assert groups.index("Suggested for this computer") < groups.index("Getting apps"), groups
    gaming = r["Gaming"][0]
    assert "graphics card" in html.unescape(gaming.get_subtitle()) and "Coding" not in r, sorted(r)
    on = next(w for w in walk(gaming) if isinstance(w, Gtk.Button))
    assert on.get_label() == "Switch on", on.get_label()
    G = settings["gui"].__globals__
    real_launch, store = G["launch"], []
    G["launch"] = lambda *a: store.append(list(a))
    on.emit("clicked")
    G["launch"] = real_launch
    assert len(store) == 1 and store[0][0] == "prime-panel" and store[0][-2:] == ["enable", "gaming"], store
    passed("Suggested for this computer: the pack, its reason, and Switch on opens its install window")
    m = r["Web browser"][0].get_model()
    browsers = our([m.get_string(i) for i in range(m.get_n_items())])
    assert browsers == ["Browser Alpha", "Browser Beta"], browsers
    passed("the browser row offers exactly the installed browsers")

    pick(rows()["Web browser"][0], "Browser Beta")
    for mime in ("x-scheme-handler/https", "x-scheme-handler/http", "text/html"):
        assert xdg_default(mime) == "browser-b.desktop", (mime, xdg_default(mime))
    passed("choosing Browser Beta makes it the default for https, http and web pages (xdg-mime agrees)")
    assert gio_open("https://example.org/").startswith("browser-b"), opened()
    passed("…and opening a link really launches Browser Beta")
    show()
    pick(rows()["Web browser"][0], "Browser Alpha")
    assert gio_open("https://example.org/").startswith("browser-a")
    passed("switching back to Browser Alpha really takes effect")

    # Both ways, so it is never just the only app, or the one that was already the default.
    for name, exe in (("Viewer Example", "viewer-example"), ("Browser Alpha", "browser-a"),
                      ("Viewer Example", "viewer-example")):
        show()
        if label_of(rows()["PDFs"][0]) == name:
            continue
        pick(rows()["PDFs"][0], name)
        assert xdg_default("application/pdf") == exe + ".desktop", xdg_default("application/pdf")
        assert gio_open(str(tmp / "sample.pdf")).startswith(exe), opened()
    passed("a PDF opens in whichever app is chosen for PDFs, switched both ways")
    for name, exe in (("Mail Other", "mail-other"), ("Mail Example", "mail-example")):
        show()
        pick(rows()["Email"][0], name)
        assert xdg_default("x-scheme-handler/mailto") == exe + ".desktop"
        assert gio_open("mailto:someone@example.org").startswith(exe), opened()
    passed("email links go to the chosen mail app, switched both ways")
    for row, primary, secondary in (
            ("Archives", "application/zip", "application/x-tar"),
            ("Documents", "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
             "application/vnd.oasis.opendocument.text")):
        show()
        pick(rows()[row][0], "Office Alpha")
        pick(rows()[row][0], "Office Beta")
        assert xdg_default(primary) == "office-b.desktop"
        assert xdg_default(secondary) == "office-a.desktop"
        passed(row + " updates only the formats a selected application supports")
    capture(win, "apps-defaults")

    # A default that points at an app which has since been removed.
    mimeapps = tmp / "cfg/mimeapps.list"
    text = mimeapps.read_text()
    text = text.replace("[Default Applications]\n", "[Default Applications]\ntext/plain=gone-editor.desktop;\n", 1)
    mimeapps.write_text(text)
    show()
    assert "Text files" in rows(), ("page after a broken default:", sorted(rows()), mimeapps.read_text())
    row = rows()["Text files"][0]
    assert "removed" in html.unescape(row.get_subtitle()) and label_of(row) == "Choose…", \
        (row.get_subtitle(), label_of(row), row.get_selected())
    passed("a default whose app was removed says so, and the menu shows nothing chosen rather than the first app")
    pick(row, "Text Example")
    assert xdg_default("text/plain") == "text-example.desktop"
    show()
    assert "removed" not in html.unescape(rows()["Text files"][0].get_subtitle())
    passed("choosing a new one fixes it")

    show()
    pick(rows()["Terminal"][0], "Terminal Beta")
    assert (tmp / "cfg/xdg-terminals.list").read_text().splitlines()[0] == "term-b.desktop"
    passed("the terminal choice is saved where terminal launchers look first")

    # ── open at login ────────────────────────────────────────────────────
    show()
    r = rows()
    old = r["Old Sync Tool"][0]
    assert not isinstance(old, Adw.SwitchRow) and "isn't installed" in html.unescape(old.get_subtitle())
    assert not any("old-sync" in u for u in at_login())
    passed("an app at login that was uninstalled is shown as such, with no dead switch — and the session agrees it won't start")
    trash = next(w for w in walk(old) if isinstance(w, Gtk.Button) and w.get_icon_name() == "user-trash-symbolic")
    assert trash.get_sensitive() and trash.is_sensitive()
    passed("…and it can still be removed")

    btn = next(w for w in walk(r["Add an app"][0]) if isinstance(w, Gtk.Button))
    btn.emit("clicked")
    wait(lambda: any(w.get_visible() and w.get_title() == "Open an app at login" for w in Gtk.Window.list_toplevels()), 5)
    d = next(w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == "Open an app at login")
    d.search.set_text("player")
    settle(.3)
    shown = [c for c in walk(d.list) if isinstance(c, Adw.ActionRow) and c.get_child_visible() and c.get_mapped()]
    titles = [html.unescape(c.get_title()) for c in shown]
    assert "Player Example" in titles and all("player" in x.lower() for x in titles), titles
    passed("the app picker finds an app by name, and only apps that match")
    capture(d, "apps-login-picker")
    next(c for c in shown if html.unescape(c.get_title()) == "Player Example").emit("activated")
    wait(lambda: not d.get_visible(), 5)
    assert "app-player\\x2dexample@autostart.service" in at_login(), at_login()
    passed("an added app is what systemd will start at the next sign-in")
    show()
    sw = rows()["Player Example"][0]
    assert sw.get_active()
    sw.set_active(False)
    settle(.3)
    assert not any("player" in u for u in at_login())
    passed("switching it off means it won't start at sign-in, and it stays in the list")
    show()
    sw = rows()["Player Example"][0]
    assert not sw.get_active()
    sw.set_active(True)
    settle(.3)
    assert any("player" in u for u in at_login())
    passed("switching it back on brings it back")
    capture(win, "apps-login")
    show()
    trash = next(w for w in walk(rows()["Player Example"][0]) if isinstance(w, Gtk.Button)
                 and w.get_icon_name() == "user-trash-symbolic")
    trash.emit("clicked")
    settle(.3)
    assert not (tmp / "cfg/autostart/player-example.desktop").exists() and not any("player" in u for u in at_login())
    show()
    assert not any(isinstance(x, Adw.SwitchRow) for x in rows().get("Player Example", []))
    passed("removing it deletes the entry and the session won't start it")

    # ── installed apps ───────────────────────────────────────────────────
    show()
    exp = rows()["Installed apps"][0]
    exp.set_expanded(True)
    settle(.2)
    names = [html.unescape(c.get_title()) for c in walk(exp) if isinstance(c, Adw.ActionRow)]
    assert set(our(names)) == {"Browser Alpha", "Browser Beta", "Mail Example", "Mail Other", "Files Example", "Text Example",
                               "Viewer Example", "Player Example", "Terminal Alpha", "Terminal Beta"}, names
    passed("installed apps lists every app on the computer")
    row = next(c for c in walk(exp) if isinstance(c, Adw.ActionRow) and html.unescape(c.get_title()) == "Mail Example")
    before = opened()
    next(w for w in walk(row) if isinstance(w, Gtk.Button)).emit("clicked")
    wait(lambda: opened() != before, 8)
    assert opened()[len(before):].startswith("mail-example")
    passed("Open really opens the app")

    # ── an app that disappears ───────────────────────────────────────────
    (tmp / "share/applications/mail-example.desktop").unlink()
    (tmp / "share/applications/mail-other.desktop").unlink()
    subprocess.run(["update-desktop-database", str(tmp / "share/applications")], capture_output=True)
    settle(1.5)   # Gio notices the folder change
    show()
    r = rows()
    row = r["Email"][0]
    assert isinstance(row, Adw.ActionRow) and not isinstance(row, Adw.ComboRow), type(row)
    assert "None installed" in html.unescape(row.get_subtitle())
    find = next(w for w in walk(row) if isinstance(w, Gtk.Button))
    assert find.get_label() == "Find an email app", find.get_label()
    G = settings["gui"].__globals__
    real_launch, store = G["launch"], []
    G["launch"] = lambda *a: store.append(list(a))
    find.emit("clicked")
    G["launch"] = real_launch
    assert store == [["gnome-software", "--mode=overview"]], store
    passed("with no mail app left, the row says so, offers no dead menu, and Find an email app opens the App Store")

    for query, title in (("default browser", "Web browser"), ("startup apps", "Add an app"),
                         ("pdf viewer", "PDFs")):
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

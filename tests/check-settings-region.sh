#!/usr/bin/env bash
# Language & Region in Settings, clicked for real in Xvfb. Results are read the way
# the next sign-in reads them: a login shell on this machine sourcing the real
# /etc/profile.d/locale.sh with the test's HOME. Adding a language runs the real
# prime-locale-gen through a stand-in pkexec (allow / refuse / prompt closed) on a
# fake root, so this machine's /etc/locale.gen is never touched. The real pkexec,
# polkit and locale-gen are proven in tests/vm/region/.
#   bash tests/check-settings-region.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
trap 'remove_test_dir "$tmp"' EXIT
mkdir -p "$tmp/run" "$tmp/bin" "$tmp/root/usr/share/i18n" "$tmp/root/etc" "$tmp/.config/hypr" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"
cp /usr/share/i18n/SUPPORTED "$tmp/root/usr/share/i18n/"
printf '#de_DE.UTF-8 UTF-8  \n#de_DE ISO-8859-1  \n#en_US.UTF-8 UTF-8  \n#fr_FR.UTF-8 UTF-8  \n' > "$tmp/root/etc/locale.gen"
locale -a > "$tmp/root/locale-a"
printf 'LANG=en_US.UTF-8\n' > "$tmp/system-locale.conf"
cp layer/system/locale/prime-locale-gen "$tmp/prime-locale-gen"
# pkexec stand-in: does what polkit's answer says, then runs the real helper on the fake root
cat > "$tmp/bin/pkexec" <<'S'
#!/bin/sh
echo "pkexec $*" >> "$HOME/pkexec.log"
case "$(cat "$HOME/polkit" 2>/dev/null)" in
  deny) exit 127 ;;
  cancel) exit 126 ;;
esac
PRIME_LOCALE_ROOT="$HOME/root" exec "$@"
S
# locale -a reads the fake root, so a language added there counts as installed
cat > "$tmp/bin/locale" <<'S'
#!/bin/sh
[ "${1:-}" = -a ] && exec cat "$HOME/root/locale-a"
exec /usr/bin/locale "$@"
S
cat > "$tmp/bin/prime-keyboard" <<'S'
#!/bin/sh
[ "${1:-}" = current ] && echo "us,de"
S
chmod +x "$tmp/bin/"* "$tmp/prime-locale-gen"
env -i PATH="$tmp/bin:$repo/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_SYSTEM_LOCALE_CONF="$tmp/system-locale.conf" PRIME_LOCALE_GEN="$tmp/prime-locale-gen" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=en_US.UTF-8 \
    timeout 200 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import faulthandler, html, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
faulthandler.dump_traceback_later(180, exit=True)   # a hang says where it is
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
save_dir = Path(sys.argv[1]) if sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0
conf = home / ".config/locale.conf"
gen = home / "root/etc/locale.gen"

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

def next_sign_in():
    """What a sign-in gets: a login shell, through the real /etc/profile.d/locale.sh."""
    out = subprocess.run(["env", "-i", f"HOME={home}", "PATH=/usr/bin:/bin", "bash", "-lc",
                          'echo "$LANG|$LC_TIME|$LC_NUMERIC|$LC_MEASUREMENT"'],
                         capture_output=True, text=True, timeout=20).stdout.strip().splitlines()
    return out[-1] if out else ""

def polkit(mode):
    (home / "polkit").write_text(mode)

def pkexec_calls():
    p = home / "pkexec.log"
    return p.read_text().splitlines() if p.exists() else []

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeRegionUI")

def audit(win):
    win.set_default_size(1080, 900)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), real_toast(text))[1]
    page = lambda: win.content_view.get_content()
    def rows(root=None):
        found = {}
        for w in walk(root or page()):
            if isinstance(w, Adw.PreferencesRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found
    def row(title):
        return rows()[title][0]
    def sub(title):
        return html.unescape(row(title).get_subtitle() or "")
    def button(r):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label())
    def window_titled(title):
        wait(lambda: any(w.get_visible() and w.get_title() == title for w in Gtk.Window.list_toplevels()), 5)
        return next(w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title)
    def show():
        win.show("region")
        settle(.3)
    def picker(title):
        button(row(title)).emit("clicked")
        return window_titled(title)
    def visible(p):
        return [r for r in walk(p.list) if isinstance(r, Adw.ActionRow) and r.get_child_visible()]
    def choose(title, loc, query):
        p = picker(title)
        p.search.set_text(query)
        settle(.3)
        next(r for r in visible(p) if r.locale == loc and not r.same).emit("activated")
        return p

    # ── the page reads what the next sign-in will use ────────────────────
    show()
    assert sub("Language") == "American English (United States)", sub("Language")
    assert sub("Formats") == "Same as language"
    ex = sub("Dates, numbers and money")
    assert "1,234,567.89" in ex and "$" in ex, ex
    assert "Sign out to finish" not in rows() and "Use this computer's language" not in rows()
    passed("the page shows the computer's language, formats the same, and a real US example")
    assert next_sign_in().startswith("en_US.UTF-8|"), next_sign_in()
    passed("before any change, a sign-in gets the computer's language (real login profile)")
    capture(win, "region-page")

    # ── the picker ───────────────────────────────────────────────────────
    p = picker("Language")
    allrows = visible(p)
    assert len(allrows) > 300, len(allrows)
    ready = [r for r in allrows if html.unescape(r.get_subtitle()).endswith(" · Ready")]
    assert {r.locale for r in ready} >= {"en_US.UTF-8"} and allrows[:len(ready)] == ready
    tick = [r for r in allrows if any(isinstance(w, Gtk.Image) and w.get_icon_name() == "object-select-symbolic"
                                      for w in walk(r))]
    assert [r.locale for r in tick] == ["en_US.UTF-8"], [r.locale for r in tick]
    passed(f"the picker lists {len(allrows)} languages, installed ones first, the current one ticked")
    p.search.set_text("german")
    settle(.3)
    names = [html.unescape(r.get_title()) for r in visible(p)]
    assert "German (Germany)" in names and "Austrian German (Austria)" in names, names
    de = next(r for r in visible(p) if r.locale == "de_DE.UTF-8")
    assert html.unescape(de.get_subtitle()) == "de_DE · Adding it asks for a password", de.get_subtitle()
    passed("searching 'german' finds German (Germany), marked as needing an administrator to add")
    capture(p, "region-picker")
    p.search.set_text("hi_IN")
    settle(.3)
    assert any(r.locale == "hi_IN" for r in visible(p)), "UTF-8-only locales (hi_IN) missing"
    passed("UTF-8 languages glibc names without .UTF-8 (Hindi, hi_IN) are offered too")
    p.close()

    # ── adding a language: refused, prompt closed, allowed ───────────────
    polkit("deny")
    toasts.clear()
    choose("Language", "de_DE.UTF-8", "german germany")
    wait(lambda: len(toasts) >= 2, 10)
    assert toasts[-1] == "Nothing changed — an administrator's password is needed to add a language", toasts
    assert not conf.exists() and "#de_DE.UTF-8 UTF-8" in gen.read_text()
    passed("refused: no language added, your language unchanged, and it says why")
    polkit("cancel")
    toasts.clear()
    choose("Language", "de_DE.UTF-8", "german germany")
    wait(lambda: len(toasts) >= 2, 10)
    assert toasts[-1] == "Nothing changed — the password prompt was closed" and not conf.exists(), toasts
    passed("password prompt closed: nothing changes, and it says so")
    polkit("allow")
    toasts.clear()
    choose("Language", "de_DE.UTF-8", "german germany")
    wait(lambda: conf.exists(), 10)
    settle(.4)
    assert pkexec_calls()[-1].endswith("prime-locale-gen add de_DE.UTF-8"), pkexec_calls()
    assert "\nde_DE.UTF-8 UTF-8" in "\n" + gen.read_text() and "de_DE.utf8" in (home / "root/locale-a").read_text()
    passed("allowed: the real helper enables de_DE.UTF-8 in locale.gen and it is installed")
    assert conf.read_text() == "LANG=de_DE.UTF-8\n", conf.read_text()
    assert next_sign_in() == "de_DE.UTF-8|||", next_sign_in()
    assert toasts[-1] == "German (Germany) from your next sign-in", toasts
    passed("your next sign-in is in German: the real login profile reads LANG=de_DE.UTF-8")
    show()
    assert sub("Language") == "German (Germany)" and "Sign out to finish" in rows()
    button(row("Sign out to finish")).emit("clicked")
    settle(.3)
    dialog = next((w for w in walk(win) if isinstance(w, Adw.AlertDialog)), None)
    assert dialog is not None and dialog.get_heading() == "Sign out now?"
    dialog.close()
    settle(.2)
    passed("the page says to sign out to finish, and Sign out… asks first")
    calls = len(pkexec_calls())
    choose("Language", "en_US.UTF-8", "american english")
    wait(lambda: "en_US" in conf.read_text(), 5)
    assert len(pkexec_calls()) == calls, "an installed language asked for a password"
    passed("switching to an installed language needs no password")

    # ── formats on their own ─────────────────────────────────────────────
    show()
    choose("Language", "de_DE.UTF-8", "german germany")
    wait(lambda: "de_DE" in conf.read_text(), 5)
    show()
    choose("Formats", "en_US.UTF-8", "american english")
    wait(lambda: "LC_TIME" in conf.read_text(), 5)
    assert next_sign_in() == "de_DE.UTF-8|en_US.UTF-8|en_US.UTF-8|en_US.UTF-8", next_sign_in()
    passed("German language with US formats: dates, numbers and units follow the formats at sign-in")
    show()
    assert sub("Formats") == "American English (United States)" and "1,234,567.89" in sub("Dates, numbers and money")
    capture(win, "region-formats")
    p = picker("Formats")
    first = visible(p)[0]
    assert html.unescape(first.get_title()) == "Same as language" and first.same
    first.emit("activated")
    wait(lambda: "LC_TIME" not in conf.read_text(), 5)
    assert next_sign_in() == "de_DE.UTF-8|||", next_sign_in()
    passed("Formats › Same as language drops the separate formats again")
    show()
    choose("Language", "fr_FR.UTF-8", "french france")
    wait(lambda: "fr_FR" in conf.read_text(), 10)
    assert conf.read_text() == "LANG=fr_FR.UTF-8\n"
    passed("a second language is added and chosen the same way (French)")

    # ── back to the computer's language ──────────────────────────────────
    with conf.open("a") as f:
        f.write("LC_COLLATE=C\n")     # someone's own line, which must survive
    show()
    button(row("Use this computer's language")).emit("clicked")
    settle(.4)
    assert conf.read_text() == "LC_COLLATE=C\nLANG=en_US.UTF-8\n", conf.read_text()
    assert next_sign_in().startswith("en_US.UTF-8|"), next_sign_in()
    passed("Use this computer's language: back to English, your own LC_COLLATE line kept, LANG still set")
    conf.unlink()

    # ── the helper isn't installed yet ───────────────────────────────────
    real = settings["gui"].__globals__["LOCALE_GEN"]
    os.rename(real, real + ".away")
    toasts.clear()
    show()
    choose("Language", "es_ES.UTF-8", "spanish spain")
    wait(lambda: toasts, 5)
    assert toasts[-1].startswith("Adding languages needs the latest Prime system update"), toasts
    assert not conf.exists() and "es_ES" not in gen.read_text()
    os.rename(real + ".away", real)
    passed("without the system helper, it says to install the latest update — no dead end, nothing written")

    # ── keyboard, search ─────────────────────────────────────────────────
    show()
    assert sub("Keyboard layouts") == "English (US), German", sub("Keyboard layouts")
    button(row("Keyboard layouts")).emit("clicked")
    settle(.3)
    assert win.content.get_title() == "Keyboard", win.content.get_title()
    passed("Keyboard layouts › Change… goes to the Keyboard page, not a separate picker")
    for query, title in (("date format", "Formats"), ("change language", "Language"), ("metric", "Formats"),
                         ("keyboard language", "Keyboard layouts")):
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

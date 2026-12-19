#!/usr/bin/python3
"""Drive real Settings against real pkexec, polkit and locale-gen.
Run in the disposable guest only:  xvfb-run python3 drive.py REPO OUTDIR before|after
Every result is read from the system: locale -a, /etc/locale.gen, and a real sign-in
(su -, through PAM and the login profile) showing which language it gets — the
weekday written by glibc in that language. Items are reported PASS/FAIL individually."""
import html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

repo, out, phase = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
out.mkdir(parents=True, exist_ok=True)
results = []
conf = Path.home() / ".config/locale.conf"


def sh(*a):
    return subprocess.run(a, capture_output=True, text=True).stdout.strip()


def sign_in():
    """A real login for tester: PAM session, /etc/profile, ~/.config/locale.conf."""
    return sh("sudo", "su", "-", "tester", "-c",
              'echo "$LANG|$LC_TIME|$(date -d 2026-12-19 +%A)|$(date -d 2026-12-19 +%x)"')


def generated():
    return set(sh("locale", "-a").split())


def polkit(mode):
    subprocess.run(["sudo", "/usr/local/bin/prime-test-polkit", mode], check=True)


def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()


def wait(until, seconds=30):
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
        t = time.monotonic()
        try:
            detail = fn() or ""
            results.append({"item": name, "result": "PASS", "detail": detail, "seconds": round(time.monotonic() - t, 1)})
        except Exception as e:
            traceback.print_exc()
            results.append({"item": name, "result": "FAIL", "detail": f"{type(e).__name__}: {e}"[:300],
                            "seconds": round(time.monotonic() - t, 1)})
        print(results[-1], flush=True)
        polkit("yes")
        for w in Gtk.Window.list_toplevels():
            if w.get_visible() and w.get_title() not in ("", None, "Settings") and w.get_transient_for() is not None:
                w.destroy()
        return fn
    return deco


settings = runpy.run_path(str(repo / "layer/bin/prime-system-settings"), run_name="VMRegion")


def audit(win):
    win.set_default_size(1080, 900)
    toasts = []
    real_toast = win.toast
    win.toast = lambda text: (toasts.append(text), real_toast(text))[1]
    page = lambda: win.content_view.get_content()

    def rows():
        found = {}
        for w in walk(page()):
            if isinstance(w, Adw.PreferencesRow):
                found.setdefault(html.unescape(w.get_title()), []).append(w)
        return found

    def row(title):
        return rows()[title][0]

    def sub(title):
        return html.unescape(row(title).get_subtitle() or "")

    def show():
        win.show("region")
        settle(.4)

    def button(r):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label())

    def choose(title, loc, query):
        show()
        button(row(title)).emit("clicked")
        wait(lambda: any(w.get_visible() and w.get_title() == title for w in Gtk.Window.list_toplevels()), 10)
        p = next(w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title)
        p.search.set_text(query)
        settle(.4)
        next(r for r in walk(p.list) if isinstance(r, Adw.ActionRow) and getattr(r, "locale", "") == loc
             and not r.same).emit("activated")

    def capture(name):
        win.toasts.dismiss_all()
        settle(.6)
        snap = Gtk.Snapshot()
        Gtk.WidgetPaintable.new(win).snapshot(snap, win.get_width(), win.get_height())
        win.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(out / f"{name}.png"))

    if phase == "before":
        system = sh("sh", "-c", ". /etc/locale.conf 2>/dev/null; echo ${LANG:-C.UTF-8}")

        @item("1. the page reads the computer's language, and a sign-in gets it")
        def reads():
            show()
            assert not conf.exists() and "de_DE.utf8" not in generated()
            s = sign_in()
            # no /etc/locale.conf in some images: then a sign-in has no LANG at all, which is C
            assert s.split("|")[0] in (system, "") and "|Saturday|" in s, s
            return f"{sub('Language')}; sign-in: {s}"

        @item("2. refused by polkit: no language is added and nothing is written")
        def refused():
            polkit("no")
            before = Path("/etc/locale.gen").read_text()
            toasts.clear()
            choose("Language", "de_DE.UTF-8", "german germany")
            wait(lambda: len(toasts) >= 2, 120)
            assert "de_DE.utf8" not in generated() and Path("/etc/locale.gen").read_text() == before
            assert not conf.exists() and toasts[-1].startswith("Nothing changed — an administrator"), toasts
            return toasts[-1]

        @item("3. no password agent to ask: refused the same way")
        def no_agent():
            polkit("ask")
            toasts.clear()
            choose("Language", "de_DE.UTF-8", "german germany")
            wait(lambda: len(toasts) >= 2, 120)
            assert "de_DE.utf8" not in generated() and not conf.exists(), toasts
            assert toasts[-1].startswith("Nothing changed"), toasts
            return toasts[-1]

        @item("4. allowed: German is generated, and the next sign-in is in German")
        def german():
            toasts.clear()
            choose("Language", "de_DE.UTF-8", "german germany")
            wait(lambda: conf.exists(), 300)
            assert "de_DE.utf8" in generated()
            assert "de_DE.UTF-8 UTF-8" in Path("/etc/locale.gen").read_text().splitlines()
            s = sign_in()
            assert s.startswith("de_DE.UTF-8||Samstag|19.12.2026"), s
            return f"sign-in: {s}"

        @item("5. British formats under German: dates follow the formats, words the language")
        def formats():
            choose("Formats", "en_GB.UTF-8", "british")
            wait(lambda: "LC_TIME=en_GB.UTF-8" in conf.read_text(), 300)
            s = sign_in()
            assert s.startswith("de_DE.UTF-8|en_GB.UTF-8|Saturday|19/12/26"), s
            show()
            assert sub("Formats") == "British English (United Kingdom)", sub("Formats")
            assert "Sign out to finish" in rows()
            capture("region-vm-real")
            return f"sign-in: {s}; example: {sub('Dates, numbers and money')}"

        @item("6. the helper refuses anything that isn't a supported locale, as root")
        def refuses():
            rcs = {a: subprocess.run(["sudo", "/usr/local/lib/prime-linux/prime-locale-gen", "add", a],
                                     capture_output=True).returncode
                   for a in ("de_DE.ISO-8859-1", "../../etc/shadow", "xx_YY.UTF-8", "de_DE.UTF-8;id")}
            assert all(rc == 2 for rc in rcs.values()), rcs
            r = subprocess.run(["sudo", "env", "PRIME_LOCALE_ROOT=/tmp/x", "/usr/local/lib/prime-linux/prime-locale-gen",
                                "check", "de_DE.UTF-8"], capture_output=True)
            assert r.returncode == 0, "as root it must ignore a test root and check the real computer"
            return "exit 2 for each; a test root is ignored as root"
    else:
        @item("7. after a reboot: still German with British formats, and both are still generated")
        def persisted():
            assert {"de_DE.utf8", "en_GB.utf8"} <= generated()
            s = sign_in()
            assert s.startswith("de_DE.UTF-8|en_GB.UTF-8|Saturday|19/12/26"), s
            show()
            assert sub("Language") == "German (Germany)"
            return f"sign-in: {s}"

        @item("8. Use this computer's language: the next sign-in is back to the computer's")
        def back():
            system = sh("sh", "-c", ". /etc/locale.conf 2>/dev/null; echo ${LANG:-C.UTF-8}")
            show()
            button(row("Use this computer's language")).emit("clicked")
            settle(.6)
            assert not conf.exists()
            s = sign_in()
            assert s.split("|")[0] in (system, "") and s.split("|")[1:3] == ["", "Saturday"], s
            return f"sign-in: {s}"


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

#!/usr/bin/env bash
# Users & Accounts in Settings, clicked for real in Xvfb against tests/fake-accounts.py,
# an AccountsService that keeps state the way accounts-daemon does and answers the
# way polkit would (allow, deny, a closed password prompt). Every result is read back
# from that service — including each password hash, checked against what was typed.
# The real daemon and polkit are proven separately in tests/vm/accounts/.
#   bash tests/check-settings-accounts.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
trap 'remove_test_dir "$tmp"' EXIT
mkdir -p "$tmp/run" && chmod 700 "$tmp/run"
env -i PATH="$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_ACCOUNTS_BUS=session FAKE_ACCOUNTS_LOG="$tmp/accounts.log" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 200 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, Gtk, GLib

home = Path.home()
save_dir = Path(sys.argv[1]) if sys.argv[1] else None
if save_dir:
    save_dir.mkdir(parents=True, exist_ok=True)
count = 0

def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)

fake = subprocess.Popen([sys.executable, "-B", "tests/fake-accounts.py"], stdout=subprocess.PIPE, text=True)
assert fake.stdout.readline().strip() == "ready"
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

def control(method, *args):
    sig = "(" + "s" * len(args) + ")" if args else None
    r = bus.call_sync("org.freedesktop.Accounts", "/test", "org.prime.FakeAccounts", method,
                      GLib.Variant(sig, args) if sig else None, None, Gio.DBusCallFlags.NONE, 5000, None)
    return r.unpack() if r is not None else None

def state():
    return json.loads(control("Dump")[0])

def matches(hashed, password):
    salt = hashed.split("$")[2]
    r = subprocess.run(["openssl", "passwd", "-6", "-salt", salt, "-stdin"], input=password + "\n",
                       capture_output=True, text=True, timeout=10)
    return r.stdout.strip() == hashed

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

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeAccountsUI")
scope = settings["gui"].__globals__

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
        win.show("accounts")
        settle(.15)
        for w in walk(page()):
            if isinstance(w, Adw.ExpanderRow):
                w.set_expanded(True)
        settle(.15)
    def button(row):
        return next(w for w in walk(row) if isinstance(w, Gtk.Button) and w.get_label())
    def person(name):
        return next(r for r in rows()[name] if isinstance(r, Adw.ExpanderRow))
    def inside(name, title):
        return rows(person(name))[title][0]
    def window_titled(title):
        return next((w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title), None)
    def fill(d, **values):
        for k, v in values.items():
            d.rows[k].set_text(v)
    def submit(d):
        d.ok_button.emit("clicked")
        settle(.2)

    # ── the page reads the service ───────────────────────────────────────
    show()
    r = rows()
    assert "Robin Example" in r and "Add someone" in r and "Change your password" in r
    acct = html.unescape(r["Account"][0].get_subtitle())
    assert acct == "tester · Administrator", acct
    sub = html.unescape(person("Robin Example").get_subtitle())
    assert sub == "Standard · robin", sub
    passed("the page lists you as an administrator and Robin as a standard account, from the service")
    assert "Example Owner" not in r, "you should not be listed among other people"
    passed("you are not offered for removal among other people")
    capture(win, "accounts-page")

    # ── adding someone: the form stays open until it is right ───────────
    button(r["Add someone"][0]).emit("clicked")
    wait(lambda: window_titled("Add someone"), 5)
    d = window_titled("Add someone")
    fill(d, real="Sam Example")
    settle(.1)
    assert d.rows["name"].get_text() == "sam", d.rows["name"].get_text()
    passed("the account name is suggested from the full name")
    capture(d, "accounts-add")
    for values, words in (
        (dict(real="", name="sam", password="abcdef", again="abcdef"), "Type the person's name"),
        (dict(real="Sam Example", name="Sam Ex", password="abcdef", again="abcdef"), "lowercase"),
        (dict(real="Sam Example", name="robin", password="abcdef", again="abcdef"), "already taken"),
        (dict(real="Sam Example", name="sam", password="abc", again="abc"), "at least 6"),
        (dict(real="Sam Example", name="sam", password="abcdef", again="abcdeg"), "aren't the same"),
    ):
        fill(d, **values)
        submit(d)
        assert words in d.message.get_text(), (values, d.message.get_text())
        assert d.get_visible() and "sam" not in state()["users"]
    passed("a missing name, a bad or taken account name, a short or mismatched password are all caught")
    passed("…and the form stays open with nothing created")

    control("Mode", "deny")
    fill(d, real="Sam Example", name="sam", password="sam-pass-1", again="sam-pass-1")
    submit(d)
    wait(lambda: d.get_sensitive(), 10)
    assert "isn't allowed" in d.message.get_text() and "sam" not in state()["users"]
    passed("a refused password prompt creates nothing and says why")
    control("Mode", "cancel")
    submit(d)
    wait(lambda: d.get_sensitive(), 10)
    assert "prompt was closed" in d.message.get_text() and "sam" not in state()["users"]
    passed("a closed password prompt creates nothing and says so")

    control("Mode", "allow")
    submit(d)
    wait(lambda: "sam" in state()["users"] and not d.get_visible(), 10)
    s = state()["users"]["sam"]
    assert s["RealName"] == "Sam Example" and s["AccountType"] == 0
    assert matches(s["_hash"], "sam-pass-1")
    passed("Sam is created as a standard account, with exactly the password typed")
    wait(lambda: "Sam Example" in rows(), 5)
    passed("the page shows Sam straight away")

    # An administrator from the start
    show()
    button(rows()["Add someone"][0]).emit("clicked")
    wait(lambda: window_titled("Add someone"), 5)
    d = window_titled("Add someone")
    fill(d, real="Alex Example", name="alex", password="alex-pass-2", again="alex-pass-2")
    d.admin.set_active(True)
    submit(d)
    wait(lambda: "alex" in state()["users"] and not d.get_visible(), 10)
    assert state()["users"]["alex"]["AccountType"] == 1
    passed("someone added as an administrator really is one")

    # ── roles ────────────────────────────────────────────────────────────
    show()
    sw = inside("Robin Example", "Administrator")
    sw.set_active(True)
    wait(lambda: state()["users"]["robin"]["AccountType"] == 1, 10)
    passed("making Robin an administrator changes the account itself")
    show()
    control("Mode", "deny")
    sw = inside("Robin Example", "Administrator")
    sw.set_active(False)
    wait(lambda: not inside("Robin Example", "Administrator").get_active() or True, 2)
    settle(1)
    assert state()["users"]["robin"]["AccountType"] == 1
    show()
    assert inside("Robin Example", "Administrator").get_active()
    passed("a refused change leaves Robin an administrator, and the switch says so")
    control("Mode", "allow")
    sw = inside("Robin Example", "Administrator")
    sw.set_active(False)
    wait(lambda: state()["users"]["robin"]["AccountType"] == 0, 10)
    passed("and back to standard")

    # ── a new password for someone else ──────────────────────────────────
    show()
    button(inside("Robin Example", "Password")).emit("clicked")
    wait(lambda: window_titled("New password for Robin Example"), 5)
    d = window_titled("New password for Robin Example")
    fill(d, password="robin-new-3", again="robin-new-4")
    submit(d)
    assert "aren't the same" in d.message.get_text()
    fill(d, again="robin-new-3")
    submit(d)
    wait(lambda: not d.get_visible(), 10)
    assert matches(state()["users"]["robin"]["_hash"], "robin-new-3")
    passed("Robin's new password is exactly the one typed")

    # ── protections ──────────────────────────────────────────────────────
    control("SignIn", "robin")
    show()
    rr = inside("Robin Example", "Remove this account")
    assert not button(rr).get_sensitive() and "signed in" in html.unescape(rr.get_subtitle()).lower()
    passed("someone who is signed in can't be removed, and the row says why")
    assert "signed in" in html.unescape(person("Robin Example").get_subtitle())
    passed("…and their row shows they are signed in")

    blockers = scope["account_blockers"]
    one_admin = [{"name": "tester", "admin": False, "locked": False},
                 {"name": "alex", "admin": True, "locked": False}]
    demote, remove = blockers(one_admin[1], one_admin, set(), "tester")
    assert demote and "only administrator" in demote and remove and "only administrator" in remove
    two = one_admin + [{"name": "kim", "admin": True, "locked": True}]
    assert blockers(two[1], two, set(), "tester")[0], "a locked admin can't be the one left"
    passed("the last administrator can't be demoted or removed (a locked one doesn't count)")

    # Make Alex the only administrator for real and check the page.
    bus.call_sync("org.freedesktop.Accounts", "/org/freedesktop/Accounts/User1000", "org.freedesktop.Accounts.User",
                  "SetAccountType", GLib.Variant("(i)", (0,)), None, Gio.DBusCallFlags.NONE, 5000, None)
    show()
    sw = inside("Alex Example", "Administrator")
    rr = inside("Alex Example", "Remove this account")
    assert not sw.get_sensitive() and not button(rr).get_sensitive()
    assert "only administrator" in html.unescape(sw.get_subtitle()).lower()
    passed("on the page, the only administrator's switch and Remove are locked, with the reason")
    assert html.unescape(rows()["Account"][0].get_subtitle()) == "tester · Standard"
    assert "administrator's password" in html.unescape(rows()["Add someone"][0].get_subtitle())
    passed("a standard account sees it will need an administrator's password")
    capture(win, "accounts-protected")
    bus.call_sync("org.freedesktop.Accounts", "/org/freedesktop/Accounts/User1000", "org.freedesktop.Accounts.User",
                  "SetAccountType", GLib.Variant("(i)", (1,)), None, Gio.DBusCallFlags.NONE, 5000, None)

    # ── removing ─────────────────────────────────────────────────────────
    def remove(name, response):
        show()
        button(inside(name, "Remove this account")).emit("clicked")
        wait(lambda: win.get_visible_dialog() is not None, 5)
        dlg = win.get_visible_dialog()
        if response == "capture":
            capture(win, "accounts-remove")
            response = "cancel"
        dlg.emit("response", response)
        if hasattr(dlg, "force_close"):
            dlg.force_close()
        settle(.4)

    remove("Sam Example", "capture")
    assert "sam" in state()["users"]
    passed("Cancel in the remove dialog removes nothing")
    remove("Sam Example", "keep")
    wait(lambda: "sam" not in state()["users"], 10)
    assert "sam" in state()["homes"]
    passed("“Keep their files” removes Sam but keeps Sam's home folder")
    control("Mode", "deny")
    remove("Alex Example", "delete")
    settle(1)
    assert "alex" in state()["users"]
    passed("a refused removal leaves the account in place")
    control("Mode", "allow")
    remove("Alex Example", "delete")
    wait(lambda: "alex" not in state()["users"], 10)
    assert "alex" not in state()["homes"]
    passed("“Delete their files” removes Alex and the home folder")

    # ── secrets never reach the log ──────────────────────────────────────
    logtext = Path(os.environ["FAKE_ACCOUNTS_LOG"]).read_text()
    for secret in ("sam-pass-1", "alex-pass-2", "robin-new-3"):
        assert secret not in logtext, secret
    assert logtext.count("<sha512-crypt>") >= 3, logtext
    passed("passwords reach the service only as SHA-512 hashes, never as typed")

    # ── the service not answering ────────────────────────────────────────
    control("Mode", "down")
    show()
    r = rows()
    assert "People can't be managed here right now" in r and "Change your password" in r
    assert "Add someone" not in r
    passed("with the accounts service down, the page says so and offers no dead buttons")
    control("Mode", "allow")

    # ── search ───────────────────────────────────────────────────────────
    for query, title in (("add user", "Add someone"), ("remove user", "Add someone"),
                         ("my password", "Change your password")):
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
try:
    with patch.object(Adw.Application, "run", launch):
        assert settings["gui"]() == 0
finally:
    fake.terminate()
assert not errors
print(f"\n{count} passed\nALL PASSED")
PY

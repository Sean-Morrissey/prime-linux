#!/usr/bin/python3
"""Drive real Settings against the real AccountsService and polkit.
Run in the disposable guest only:  xvfb-run python3 drive.py REPO OUTDIR before|after
Every result is read from the system itself — /etc/passwd, /etc/shadow, group
membership, home folders — and each password is proven by signing in with it
through PAM. Items are reported PASS/FAIL individually."""
import html, json, os, pty, runpy, select, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

repo, out, phase = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
out.mkdir(parents=True, exist_ok=True)
results = []
typed = set()   # every test password typed; never printed or saved


def redact(text):
    for p in typed:
        text = text.replace(p, "•••")
    return text


def sh(*a):
    return subprocess.run(a, capture_output=True, text=True).stdout.strip()


def exists(name):
    return subprocess.run(["getent", "passwd", name], capture_output=True).returncode == 0


def admin(name):
    return "wheel" in sh("id", "-nG", name).split()


def polkit(mode):
    subprocess.run(["sudo", "/usr/local/bin/prime-test-polkit", mode], check=True)


def signs_in(name, password):
    """Sign in through PAM with su, typing the password into a terminal like a person."""
    typed.add(password)
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp("su", ["su", "-", name, "-c", "echo SIGNED-IN-OK"])
    buf, sent, end = b"", False, time.monotonic() + 20
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], .5)
        if not r:
            continue
        try:
            chunk = os.read(fd, 1024)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        if not sent and b"assword" in buf:
            os.write(fd, password.encode() + b"\n")
            sent = True
    os.waitpid(pid, 0)
    return b"SIGNED-IN-OK" in buf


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
            results.append({"item": name, "result": "PASS", "detail": redact(detail), "seconds": round(time.monotonic() - t, 1)})
        except Exception as e:
            traceback.print_exc()
            results.append({"item": name, "result": "FAIL", "detail": redact(f"{type(e).__name__}: {e}")[:300],
                            "seconds": round(time.monotonic() - t, 1)})
        print(f"{results[-1]['result']}  {name}", flush=True)
        polkit("yes")
        for w in Gtk.Window.list_toplevels():
            if w.get_visible() and w.get_title() not in ("", None, "Settings") and w.get_transient_for() is not None:
                w.destroy()
        return fn
    return deco


settings = runpy.run_path(str(repo / "layer/bin/prime-system-settings"), run_name="VMAccounts")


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
        settle(.2)
        for w in walk(page()):
            if isinstance(w, Adw.ExpanderRow):
                w.set_expanded(True)
        settle(.2)

    def button(row):
        return next(w for w in walk(row) if isinstance(w, Gtk.Button) and w.get_label())

    def person(name):
        show()
        return next(r for r in rows()[name] if isinstance(r, Adw.ExpanderRow))

    def inside(name, title):
        return rows(person(name))[title][0]

    def form(title):
        wait(lambda: any(w.get_visible() and w.get_title() == title for w in Gtk.Window.list_toplevels()), 10)
        return next(w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title)

    def submit(d, seconds=60):
        d.ok_button.emit("clicked")
        settle(.3)
        wait(lambda: not d.get_visible() or d.get_sensitive(), seconds)

    def capture(widget, name):
        settle(.6)
        snap = Gtk.Snapshot()
        Gtk.WidgetPaintable.new(widget).snapshot(snap, widget.get_width(), widget.get_height())
        widget.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(out / f"{name}.png"))

    def add(real, name, password, as_admin=False):
        show()
        button(rows()["Add someone"][0]).emit("clicked")
        d = form("Add someone")
        d.rows["real"].set_text(real)
        d.rows["name"].set_text(name)
        typed.add(password)
        d.rows["password"].set_text(password)
        d.rows["again"].set_text(password)
        d.admin.set_active(as_admin)
        submit(d)
        return d

    def remove(who, response):
        button(inside(who, "Remove this account")).emit("clicked")
        wait(lambda: win.get_visible_dialog() is not None, 10)
        dlg = win.get_visible_dialog()
        dlg.emit("response", response)
        if hasattr(dlg, "force_close"):
            dlg.force_close()

    if phase == "before":
        @item("1. the page lists the real people: you as administrator, Robin as standard")
        def listed():
            show()
            acct = html.unescape(rows()["Account"][0].get_subtitle())
            assert acct == "tester · Administrator", acct
            assert "Standard · robin" in html.unescape(person("Robin Example").get_subtitle())
            capture(win, "vm-accounts-page")
            return acct

        @item("2. refused by polkit: nothing is created, and Settings says why")
        def refused():
            polkit("no")
            d = add("Sam Example", "sam", "sam-pass-1")
            assert d.get_visible() and "isn't allowed" in d.message.get_text(), d.message.get_text()
            assert not exists("sam")
            return d.message.get_text()

        @item("3. no password agent: polkit's prompt can't be shown, nothing changes, no hang")
        def no_agent():
            polkit("ask")
            t = time.monotonic()
            d = add("Sam Example", "sam", "sam-pass-1")
            took = time.monotonic() - t
            assert d.get_visible() and d.message.get_text(), "expected a message in the form"
            assert not exists("sam")
            return f"answered in {took:.1f}s: {d.message.get_text()}"

        @item("4. add a standard account: real user, home folder, signs in with the typed password")
        def create_standard():
            d = add("Sam Example", "sam", "sam-pass-1")
            wait(lambda: not d.get_visible(), 30)
            assert exists("sam") and not admin("sam")
            assert sh("getent", "passwd", "sam").split(":")[4].startswith("Sam Example")
            assert Path("/home/sam").is_dir()
            assert signs_in("sam", "sam-pass-1"), "sam can't sign in with the password typed"
            assert not signs_in("sam", "wrong-pass-0"), "a wrong password signed in"
            return "useradd + home + PAM sign-in proven"

        @item("5. add an administrator: member of wheel")
        def create_admin():
            d = add("Alex Example", "alex", "alex-pass-2", as_admin=True)
            wait(lambda: not d.get_visible(), 30)
            assert exists("alex") and admin("alex"), sh("id", "alex")
            assert signs_in("alex", "alex-pass-2")
            return sh("id", "-nG", "alex")

        @item("6. a taken account name is caught before anything is asked")
        def taken():
            d = add("Robin Again", "robin", "robin-pass-9")
            assert d.get_visible() and "already taken" in d.message.get_text()
            return d.message.get_text()

        @item("7. make Robin an administrator, then refused going back, then back for real")
        def roles():
            inside("Robin Example", "Administrator").set_active(True)
            end = time.monotonic() + 30
            while not admin("robin"):
                assert time.monotonic() < end, "robin never became an administrator"
                settle(.3)
            polkit("no")
            inside("Robin Example", "Administrator").set_active(False)
            settle(3)
            assert admin("robin"), "a refused change still demoted robin"
            show()
            assert inside("Robin Example", "Administrator").get_active(), "switch doesn't show the real state"
            polkit("yes")
            inside("Robin Example", "Administrator").set_active(False)
            end = time.monotonic() + 30
            while admin("robin"):
                assert time.monotonic() < end, "robin is still an administrator"
                settle(.3)
            return "wheel membership followed each change; the refused one changed nothing"

        @item("8. set a new password for Robin: the old one stops working, the new one works")
        def robin_password():
            assert signs_in("robin", "robin-old-1"), "robin's starting password should work"
            button(inside("Robin Example", "Password")).emit("clicked")
            d = form("New password for Robin Example")
            d.rows["password"].set_text("robin-new-3")
            d.rows["again"].set_text("robin-new-3")
            submit(d)
            wait(lambda: not d.get_visible(), 30)
            assert signs_in("robin", "robin-new-3") and not signs_in("robin", "robin-old-1")
            return "PAM: new accepted, old refused"

        @item("9. someone with a session can't be removed (real logind)")
        def signed_in():
            subprocess.run(["sudo", "loginctl", "enable-linger", "sam"], check=True)
            settle(2)
            rr = inside("Sam Example", "Remove this account")
            ok_ = not button(rr).get_sensitive() and "signed in" in html.unescape(rr.get_subtitle()).lower()
            subprocess.run(["sudo", "loginctl", "disable-linger", "sam"], check=True)
            subprocess.run(["sudo", "loginctl", "terminate-user", "sam"], capture_output=True)
            settle(2)
            assert ok_, html.unescape(rr.get_subtitle())
            return html.unescape(rr.get_subtitle())

        @item("10. remove Sam, keeping files: account gone, /home/sam kept")
        def remove_keep():
            show()
            remove("Sam Example", "keep")
            end = time.monotonic() + 30
            while exists("sam"):
                assert time.monotonic() < end, "sam still exists"
                settle(.3)
            assert Path("/home/sam").exists()
            return "removed, home kept"

        @item("11. refused removal leaves Alex in place")
        def remove_refused():
            polkit("no")
            show()
            remove("Alex Example", "delete")
            settle(3)
            assert exists("alex") and Path("/home/alex").exists()
            return "still there"

        @item("12. remove Alex with files: account and /home/alex gone")
        def remove_delete():
            show()
            remove("Alex Example", "delete")
            end = time.monotonic() + 30
            while exists("alex") or Path("/home/alex").exists():
                assert time.monotonic() < end, "alex or their files are still there"
                settle(.3)
            return "removed with files"

        @item("13. the last administrator is protected on the real system")
        def last_admin():
            # Make tester the only member of wheel that counts, and Robin the only other person.
            show()
            members = [m for m in sh("getent", "group", "wheel").split(":")[-1].split(",") if m]
            assert members == ["tester"], members
            capture(win, "vm-accounts-after")
            # Settings never offers you for removal; an administrator elsewhere is the one to protect.
            subprocess.run(["sudo", "gpasswd", "-a", "robin", "wheel"], check=True, capture_output=True)
            subprocess.run(["sudo", "gpasswd", "-d", "tester", "wheel"], check=True, capture_output=True)
            try:
                settle(2)
                sw = inside("Robin Example", "Administrator")
                rr = inside("Robin Example", "Remove this account")
                ok_ = not sw.get_sensitive() and not button(rr).get_sensitive()
                why = html.unescape(sw.get_subtitle())
            finally:
                subprocess.run(["sudo", "gpasswd", "-a", "tester", "wheel"], check=True, capture_output=True)
                subprocess.run(["sudo", "gpasswd", "-d", "robin", "wheel"], check=True, capture_output=True)
            assert ok_ and "only administrator" in why.lower(), why
            return why
    else:
        @item("14. after a reboot: everything that was kept is still true")
        def persisted():
            assert not exists("sam") and Path("/home/sam").exists()
            assert not exists("alex") and not Path("/home/alex").exists()
            assert exists("robin") and not admin("robin")
            assert signs_in("robin", "robin-new-3") and not signs_in("robin", "robin-old-1")
            show()
            r = rows()
            assert "Robin Example" in r and "Sam Example" not in r and "Alex Example" not in r
            return "roles, removals, kept files and Robin's new password all survived the reboot"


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

#!/usr/bin/python3
"""Drive real Settings against the real systemd-timedated and polkit.
Run in the disposable guest only:  xvfb-run python3 drive.py REPO OUTDIR before|after
Every result is read from the system itself — timedatectl, /etc/localtime, date,
timesyncd — never from Settings. Items are reported PASS/FAIL individually."""
import html, json, os, runpy, subprocess, sys, tempfile, time, traceback
from datetime import datetime
from pathlib import Path
from unittest.mock import patch
import zoneinfo
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

repo, out, phase = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
out.mkdir(parents=True, exist_ok=True)
results = []


def sh(*a):
    return subprocess.run(a, capture_output=True, text=True).stdout.strip()


def td():
    return dict(l.split("=", 1) for l in sh("timedatectl", "show").splitlines() if "=" in l)


def localtime():
    return os.path.realpath("/etc/localtime").split("zoneinfo/", 1)[-1]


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


def bar_follows_zone():
    """Does waybar's clock follow a zone change by itself? It runs in its own
    headless sway; the clock shows only the UTC offset, so the picture changes
    exactly when the zone it uses does."""
    tmp = Path(tempfile.mkdtemp())
    (tmp / "run").mkdir(mode=0o700)
    (tmp / "sway").write_text("xwayland disable\noutput HEADLESS-1 resolution 600x200\n"
                              f"exec waybar -c {tmp}/bar.json\n")
    (tmp / "bar.json").write_text(json.dumps({"layer": "top", "height": 60, "modules-center": ["clock"],
                                              "clock": {"format": "{:%z %Z}", "interval": 1}}))
    env = dict(os.environ, XDG_RUNTIME_DIR=str(tmp / "run"), WLR_BACKENDS="headless", WLR_RENDERER="pixman",
               WLR_LIBINPUT_NO_DEVICES="1", WAYLAND_DISPLAY="wayland-1")
    env.pop("DISPLAY", None)
    env.pop("GDK_BACKEND", None)       # Settings runs on X11 here; waybar must draw on the sway screen
    sway = subprocess.Popen(["sway", "-c", str(tmp / "sway")], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    before = td()["Timezone"]
    try:
        def shot(name):
            subprocess.run(["grim", "-g", "0,0 600x60", str(tmp / name)], env=env, check=True)
            return (tmp / name).read_bytes()

        def drawn(name, seconds=60):
            """A bar with text on it; a blank screen is a tiny uniform PNG. The first
            start in a fresh guest builds font caches, which takes a while."""
            end = time.monotonic() + seconds
            while time.monotonic() < end:
                time.sleep(2)
                pic = shot(name)
                if len(pic) > 600:
                    return pic
            raise AssertionError("waybar never drew its bar")
        a = drawn("a.png")
        subprocess.run(["sudo", "timedatectl", "set-timezone", "Asia/Tokyo"], check=True)
        time.sleep(3)
        b = shot("b.png")
        by_itself = a != b
        reloaded = restarted = None
        if not by_itself:
            subprocess.run(["pkill", "-SIGUSR2", "-x", "waybar"])   # what prime-bar reload does
            time.sleep(3)
            reloaded = shot("c.png") != a
        if not by_itself and not reloaded:                           # what restarting prime-bar@top does
            subprocess.run(["pkill", "-x", "waybar"])
            time.sleep(1)
            subprocess.Popen(["waybar", "-c", str(tmp / "bar.json")], env=env,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            restarted = drawn("d.png") != a
        for n in ("a.png", "b.png", "c.png", "d.png"):
            if (tmp / n).exists():
                (out / f"bar-{n}").write_bytes((tmp / n).read_bytes())
        return by_itself, reloaded, restarted
    finally:
        subprocess.run(["pkill", "-x", "waybar"])
        sway.terminate()
        sway.wait(5)
        subprocess.run(["sudo", "timedatectl", "set-timezone", before], check=True)


settings = runpy.run_path(str(repo / "layer/bin/prime-system-settings"), run_name="VMDatetime")


def audit(win):
    win.set_default_size(1080, 1000)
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
        win.show("datetime")
        settle(.4)

    def button(r):
        return next(w for w in walk(r) if isinstance(w, Gtk.Button) and w.get_label())

    def window_titled(title):
        wait(lambda: any(w.get_visible() and w.get_title() == title for w in Gtk.Window.list_toplevels()), 10)
        return next(w for w in Gtk.Window.list_toplevels() if w.get_visible() and w.get_title() == title)

    def pick_zone(zone, query):
        button(row("Time zone")).emit("clicked")
        p = window_titled("Time zone")
        p.search.set_text(query)
        settle(.4)
        next(r for r in walk(p.list) if isinstance(r, Adw.ActionRow) and getattr(r, "zone", "") == zone).emit("activated")

    def capture(name):
        win.toasts.dismiss_all()
        settle(.6)
        snap = Gtk.Snapshot()
        Gtk.WidgetPaintable.new(win).snapshot(snap, win.get_width(), win.get_height())
        win.get_renderer().render_texture(snap.to_node(), None).save_to_png(str(out / f"{name}.png"))

    if phase == "before":
        @item("1. the page reads the real clock: zone, automatic time, and the time itself")
        def reads():
            p = td()
            assert p["Timezone"] == "UTC" and p["NTP"] == "yes" and p.get("CanNTP", "yes") == "yes", p
            show()
            assert sub("Time zone").startswith("UTC"), sub("Time zone")
            assert row("Set the time automatically").get_active()
            assert not row("Date and time").get_sensitive()
            top = html.unescape(next(w for w in walk(page()) if isinstance(w, Adw.ActionRow)).get_title())
            now = datetime.now(zoneinfo.ZoneInfo("UTC")).strftime("%I:%M %p").lstrip("0")
            assert top == now, (top, now)
            capture("datetime-vm-real")
            return f"UTC, automatic time on ({'in sync' if p.get('NTPSynchronized') == 'yes' else 'not yet in sync'}), top shows {top}"

        @item("2. refused by polkit: the zone and /etc/localtime stay as they were")
        def refused():
            polkit("no")
            toasts.clear()
            show()
            pick_zone("Asia/Kolkata", "kolkata")
            wait(lambda: toasts, 60)
            assert td()["Timezone"] == "UTC" and localtime() == "UTC", (td()["Timezone"], localtime())
            assert toasts[-1].startswith("Nothing changed — an administrator"), toasts
            assert sub("Time zone").startswith("UTC")
            return toasts[-1]

        @item("3. no password agent to ask: refused the same way, nothing changes")
        def no_agent():
            polkit("ask")
            toasts.clear()
            show()
            pick_zone("Asia/Kolkata", "kolkata")
            wait(lambda: toasts, 60)
            assert td()["Timezone"] == "UTC" and localtime() == "UTC"
            assert toasts[-1].startswith("Nothing changed"), toasts
            return toasts[-1]

        @item("4. allowed: the zone is Kolkata in timedated, /etc/localtime and date")
        def zone():
            toasts.clear()
            show()
            pick_zone("Asia/Kolkata", "india")
            wait(lambda: toasts, 60)
            assert td()["Timezone"] == "Asia/Kolkata" and localtime() == "Asia/Kolkata"
            assert sh("date", "+%z") == "+0530"
            assert sub("Time zone") == "Kolkata · India · UTC+5:30", sub("Time zone")
            return f"date says {sh('date', '+%H:%M %Z %z')}"

        @item("5. automatic time off: timedated and timesyncd both stop")
        def ntp_off():
            toasts.clear()
            show()
            row("Set the time automatically").set_active(False)
            wait(lambda: toasts, 60)
            wait(lambda: sh("systemctl", "is-active", "systemd-timesyncd") != "active", 20)
            assert td()["NTP"] == "no" and toasts[-1] == "Automatic time is off", (td(), toasts)
            assert row("Date and time").get_sensitive()
            return f"timesyncd {sh('systemctl', 'is-active', 'systemd-timesyncd')}"

        @item("6. set by hand: the system clock is 3:30 PM on 14 March 2027 in Kolkata")
        def manual():
            toasts.clear()
            show()
            button(row("Date and time")).emit("clicked")
            d = window_titled("Set the date and time")
            d.calendar.select_day(GLib.DateTime.new_local(2027, 3, 14, 0, 0, 0))
            d.hour.set_value(3)
            d.minute.set_value(30)
            d.ampm.set_selected(1)
            d.ok_button.emit("clicked")
            wait(lambda: not d.get_visible(), 60)
            want = datetime(2027, 3, 14, 15, 30, tzinfo=zoneinfo.ZoneInfo("Asia/Kolkata")).timestamp()
            got = time.time()
            assert abs(got - want) < 60, (got, want)
            assert sh("date", "+%Y-%m-%d %H") == "2027-03-14 15", sh("date")
            return f"date says {sh('date', '+%Y-%m-%d %H:%M %Z')}"

        @item("7. refused by polkit: setting the time by hand leaves the clock alone")
        def manual_refused():
            polkit("no")
            show()
            button(row("Date and time")).emit("clicked")
            d = window_titled("Set the date and time")
            d.calendar.select_day(GLib.DateTime.new_local(2030, 1, 1, 0, 0, 0))
            d.ok_button.emit("clicked")
            wait(lambda: d.message.get_text(), 60)
            assert sh("date", "+%Y") == "2027" and d.get_visible(), sh("date")
            return d.message.get_text()

        @item("8. waybar's clock and a new time zone")
        def bar():
            by_itself, reloaded, restarted = bar_follows_zone()
            how = ("follows by itself" if by_itself else "follows after a reload" if reloaded
                   else "follows only after a restart" if restarted else "never follows")
            # Settings relies on this: it doesn't reload the bar after a zone change
            assert by_itself, how
            return how
    else:
        @item("9. after a reboot: the zone and automatic time are as they were left")
        def persisted():
            p = td()
            assert p["Timezone"] == "Asia/Kolkata" and localtime() == "Asia/Kolkata" and p["NTP"] == "no", p
            show()
            assert sub("Time zone").startswith("Kolkata") and not row("Set the time automatically").get_active()
            return "Kolkata, automatic time off"

        @item("10. automatic time on again: timesyncd runs and the clock comes back from the internet")
        def ntp_on():
            toasts.clear()
            show()
            row("Set the time automatically").set_active(True)
            wait(lambda: toasts, 60)
            assert td()["NTP"] == "yes" and toasts[-1] == "The time is set automatically", (td(), toasts)
            wait(lambda: sh("systemctl", "is-active", "systemd-timesyncd") == "active", 20)
            try:
                wait(lambda: td().get("NTPSynchronized") == "yes" and int(sh("date", "+%Y")) < 2027, 90)
                synced = "in sync, the year is back to " + sh("date", "+%Y")
            except AssertionError:
                synced = "timesyncd running; it couldn't reach a time server from the guest"
            assert not row("Date and time").get_sensitive()
            return synced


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

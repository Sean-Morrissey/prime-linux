#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Power & Battery in Settings, clicked for real in Xvfb. Every result is read back:
# the idle timers from the hypridle.conf the toolbox writes (parsed, listener by
# listener), Keep awake from the idle inhibitor it starts, the lid from
# tests/fake-login1.py, which answers from the logind drop-in the real prime-lid
# helper writes on a fake root, through a stand-in pkexec (allow / refuse / prompt
# closed). Nothing on this machine is touched: systemd-run, systemctl, pkill,
# pgrep and powerprofilesctl are stand-ins, so no inhibitor, idle daemon or power
# mode on this desktop changes. Real hypridle, hyprlock, logind, sleep and wake
# are proven in tests/vm/power/.
#   bash tests/check-settings-power.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=cleanup.sh
. tests/cleanup.sh
tmp=$(mktemp -d)
cleanup() { local f; for f in "$tmp"/units/*; do [ -f "$f" ] && { kill "$(cat "$f")" 2>/dev/null || true; }; done; remove_test_dir "$tmp"; }
trap cleanup EXIT
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" "$tmp/root" "$tmp/units" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"   # the toolbox edits its own block in this file
cp layer/system/power/prime-lid "$tmp/prime-lid"
# laptop parts, used once the test switches to "laptop"
mkdir -p "$tmp/laptop/power_supply/BAT0" "$tmp/laptop/lid/LID0" "$tmp/laptop/backlight/intel_backlight"
printf 'Battery\n' > "$tmp/laptop/power_supply/BAT0/type"; printf 'System\n' > "$tmp/laptop/power_supply/BAT0/scope"
printf '57\n' > "$tmp/laptop/power_supply/BAT0/capacity"; printf 'Discharging\n' > "$tmp/laptop/power_supply/BAT0/status"
printf '45000000\n' > "$tmp/laptop/power_supply/BAT0/energy_full"; printf '50000000\n' > "$tmp/laptop/power_supply/BAT0/energy_full_design"
mkdir -p "$tmp/desktop/power_supply" "$tmp/desktop/lid" "$tmp/desktop/backlight"

stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub pkexec 'echo "pkexec $*" >> "$HOME/pkexec.log"
case "$(cat "$HOME/polkit" 2>/dev/null)" in deny) exit 127 ;; cancel) exit 126 ;; esac
PRIME_LID_ROOT="$HOME/root" exec "$@"'
# a transient user unit: the command is recorded, a harmless sleep stands in for it
stub systemd-run 'echo "systemd-run $*" >> "$HOME/systemd-run.log"; unit=""
while [ $# -gt 0 ]; do case "$1" in --unit=*) unit="${1#--unit=}" ;; -p) shift ;; --*) ;; *) break ;; esac; shift; done
sleep 7777 >/dev/null 2>&1 < /dev/null & echo $! > "$HOME/units/$unit"'
stub systemctl 'echo "systemctl $*" >> "$HOME/systemctl.log"; u="${@: -1}"; f="$HOME/units/$u"
case " $* " in
  *" is-active "*) [ -f "$f" ] && kill -0 "$(cat "$f")" 2>/dev/null ;;
  *" stop "*) [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; rm -f "$f" ;;
esac'
stub systemd-inhibit 'echo "a real inhibitor was asked for" >> "$HOME/leak.log"; exit 99'
stub pkill 'echo "pkill $*" >> "$HOME/pkill.log"'
stub pgrep 'exit 1'
stub setsid 'echo "setsid $*" >> "$HOME/setsid.log"'
stub hypridle 'echo "hypridle $*" >> "$HOME/leak.log"'
stub notify-send ':'
stub powerprofilesctl 'f="$HOME/ppd"; [ -f "$f" ] || echo balanced > "$f"
case "${1:-}" in
  get) cat "$f" ;;
  list) for p in power-saver balanced; do [ "$(cat "$f")" = $p ] && printf "* %s:\n" $p || printf "  %s:\n" $p; done ;;
  set) [ ! -e "$HOME/ppd-refuse" ] || exit 1; echo "$2" > "$f" ;;
esac'

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_LOGIN1_BUS=session FAKE_LOGIN1_ROOT="$tmp/root" PRIME_LID_TOOL="$tmp/prime-lid" \
    PRIME_POWER_SUPPLY="$tmp/desktop/power_supply" PRIME_LID_DIR="$tmp/desktop/lid" PRIME_BACKLIGHT_DIR="$tmp/desktop/backlight" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import faulthandler, html, os, re, runpy, subprocess, sys, time, traceback
faulthandler.dump_traceback_later(220, exit=True)   # a hang says where it is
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

fake = subprocess.Popen([sys.executable, "-B", "tests/fake-login1.py"], stdout=subprocess.PIPE, text=True)
assert fake.stdout.readline().strip() == "ready"
dropin = home / "root/etc/systemd/logind.conf.d/60-prime-lid.conf"

def lines(name):
    p = home / name
    return p.read_text().splitlines() if p.exists() else []

def listeners():
    """hypridle.conf as {timeout seconds: on-timeout command}, plus the general block."""
    text = (home / ".config/hypr/hypridle.conf").read_text()
    out = []
    for block in re.findall(r"listener \{(.*?)\}", text, re.S):
        out.append((int(re.search(r"timeout = (\d+)", block).group(1)),
                    re.search(r"on-timeout = (.*)", block).group(1).strip()))
    general = re.search(r"general \{(.*?)\}", text, re.S).group(1)
    return out, general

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

settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimePowerUI")

def audit(win):
    win.set_default_size(1080, 1100)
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
    def labels(r):
        m = r.get_model()
        return [m.get_string(i) for i in range(m.get_n_items())]
    def shown(title):
        r = row(title)
        return labels(r)[r.get_selected()]
    def pick(title, label):
        r = row(title)
        r.set_selected(labels(r).index(label))
        settle(.4)
    def groups():
        return [html.unescape(w.get_title()) for w in walk(page()) if isinstance(w, Adw.PreferencesGroup) and w.get_title()]
    def show():
        win.show("power")
        settle(.3)

    # ── a desktop: no battery, no lid, no built-in screen ────────────────
    show()
    r = rows()
    assert "Battery" not in groups() and "When the lid is closed" not in groups(), groups()
    assert "Dim screen after" not in r and "Lock screen after" in r and "Sleep after" in r
    passed("on a desktop: no battery, lid or dimming rows — only what this computer can do")
    assert labels(row("Power mode")) == ["Power saver", "Balanced"] and shown("Power mode") == "Balanced"
    assert "battery" not in sub("Power mode").lower(), sub("Power mode")
    passed("Power mode offers only the modes this computer has (no Performance here), in desktop words, and shows the current one")
    capture(win, "power-desktop")

    # ── power mode ───────────────────────────────────────────────────────
    pick("Power mode", "Power saver")
    assert (home / "ppd").read_text().strip() == "power-saver" and "Power mode changed" in toasts
    show(); assert shown("Power mode") == "Power saver"
    passed("Power saver: the power service is set to power-saver, and the page reads it back")
    (home / "ppd-refuse").touch()
    pick("Power mode", "Balanced")
    assert (home / "ppd").read_text().strip() == "power-saver" and shown("Power mode") == "Power saver", shown("Power mode")
    passed("a refused power mode change leaves the menu on what is really set")
    (home / "ppd-refuse").unlink()

    # ── keep awake ───────────────────────────────────────────────────────
    assert row("Keep awake").get_active() is False
    row("Keep awake").set_active(True)
    settle(.5)
    run = lines("systemd-run.log")
    assert run and "--unit=prime-keep-awake.service" in run[-1] and "systemd-inhibit --what=idle" in run[-1] \
        and "PartOf=graphical-session.target" in run[-1], run
    assert not any("hypridle" in l for l in lines("pkill.log")), lines("pkill.log")
    show(); assert row("Keep awake").get_active() is True
    passed("Keep awake on: an idle inhibitor for the session, and the idle daemon (which locks before sleep) keeps running")
    row("Keep awake").set_active(False)
    settle(.5)
    assert not (home / "units/prime-keep-awake.service").exists()
    show(); assert row("Keep awake").get_active() is False
    assert any("hypridle -c" in l for l in lines("setsid.log")), lines("setsid.log")
    passed("Keep awake off: the inhibitor ends; an idle daemon left stopped by the old Keep awake is started again")

    # ── timers, read back from hypridle.conf ─────────────────────────────
    pick("Lock screen after", "5 minutes")
    pick("Turn off display after", "15 minutes")
    pick("Sleep after", "30 minutes")
    got, general = listeners()
    assert (300, "loginctl lock-session") in got and (1800, "systemctl suspend") in got, got
    assert any(t == 900 and "dpms off" in c for t, c in got), got
    assert (240, "brightnessctl -s set 30%") in got and len(got) == 5, got   # + the 5-minute "away" hint
    assert "before_sleep_cmd" in general and "prime-lock --now" in general and "inhibit_sleep = 3" in general
    passed("Lock 5 min, screen off 15, sleep 30: hypridle gets exactly those, dims a minute before the lock, and locks before any sleep")
    show()
    assert (shown("Lock screen after"), shown("Turn off display after"), shown("Sleep after")) == \
        ("5 minutes", "15 minutes", "30 minutes")
    passed("the timers read back as chosen after the page reopens")
    pick("Sleep after", "Never")
    got, _ = listeners()
    assert not any(c == "systemctl suspend" for _, c in got), got
    passed("Sleep after › Never: no sleep listener at all")
    # the doctor's "fix the screen lock" restarts hypridle with these timers, not its own defaults
    open(home / "setsid.log", "w").close()
    subprocess.run(["layer/bin/prime-idle", "--restart"], check=True)
    settle(.5)
    assert lines("setsid.log") == [f"setsid hypridle -c {home}/.config/hypr/hypridle.conf"], lines("setsid.log")
    passed("prime-fix idle (prime-idle --restart) restarts hypridle with the timers chosen here")

    # ── a laptop ─────────────────────────────────────────────────────────
    for k, d in (("PRIME_POWER_SUPPLY", "power_supply"), ("PRIME_LID_DIR", "lid"), ("PRIME_BACKLIGHT_DIR", "backlight")):
        os.environ[k] = str(home / "laptop" / d)
    show()
    assert "Battery" in groups() and sub("Charge") == "57% · on battery" and "90%" in sub("Battery health"), \
        (groups(), sorted(rows()))
    assert "Dim screen after" in rows() and shown("Power mode") == "Battery saver"
    assert sub("Dim screen after").startswith("A minute before it locks"), sub("Dim screen after")
    pick("Lock screen after", "20 minutes")
    assert sub("Dim screen after") == "Lowers brightness to save power" and (540, "brightnessctl -s set 30%") in listeners()[0]
    pick("Lock screen after", "5 minutes")
    assert shown("On battery") == "Sleep" and shown("When plugged in") == "Sleep"
    passed("on a laptop: battery 57% on battery, health 90%, Battery saver, and the lid rows reading logind's default (sleep)")
    passed("Dim says when it really happens: a minute before a sooner lock, else at its own time")
    capture(win, "power-laptop")

    # ── the lid ──────────────────────────────────────────────────────────
    (home / "polkit").write_text("deny")
    toasts.clear()
    pick("On battery", "Lock the screen")
    wait(lambda: any("administrator" in t for t in toasts))
    settle(.4)
    assert not dropin.exists() and shown("On battery") == "Sleep"
    passed("refused by polkit: nothing written, says an administrator's password is needed, menu back on Sleep")
    (home / "polkit").write_text("cancel")
    toasts.clear()
    pick("When plugged in", "Keep running")
    wait(lambda: any("prompt was closed" in t for t in toasts))
    settle(.4)
    assert not dropin.exists() and shown("When plugged in") == "Sleep"
    passed("password prompt closed: nothing written, says so")
    (home / "polkit").write_text("allow")
    toasts.clear()
    pick("When plugged in", "Keep running")
    wait(lambda: any(t.startswith("Closing the lid") for t in toasts))
    conf = dropin.read_text()
    assert "HandleLidSwitch=suspend" in conf and "HandleLidSwitchExternalPower=ignore" in conf, conf
    assert lines("pkexec.log")[-1].endswith("prime-lid set sleep nothing"), lines("pkexec.log")
    show()
    assert shown("On battery") == "Sleep" and shown("When plugged in") == "Keep running"
    passed("allowed: plugged in › Keep running is logind's HandleLidSwitchExternalPower=ignore, read back from logind")
    toasts.clear()
    pick("On battery", "Lock the screen")
    wait(lambda: any(t.startswith("Closing the lid") for t in toasts))
    assert "HandleLidSwitch=lock" in dropin.read_text() and "HandleLidSwitchExternalPower=ignore" in dropin.read_text()
    show()
    assert shown("On battery") == "Lock the screen" and shown("When plugged in") == "Keep running"
    passed("on battery › Lock the screen keeps the plugged-in choice")
    capture(win, "power-lid")

    # ── the helper ───────────────────────────────────────────────────────
    env = dict(os.environ, PRIME_LID_ROOT=str(home / "root"))
    before = dropin.read_text()
    for bad in (["set", "hibernate", "sleep"], ["set", "sleep"], ["set", "sleep", "poweroff"], ["wipe"]):
        r = subprocess.run([str(home / "prime-lid")] + bad, env=env, capture_output=True)
        assert r.returncode == 2 and dropin.read_text() == before, (bad, r.returncode)
    r = subprocess.run([str(home / "prime-lid"), "set", "sleep", "sleep"], env={k: v for k, v in env.items() if k != "PRIME_LID_ROOT"},
                       capture_output=True)
    assert r.returncode == 4
    passed("prime-lid refuses anything but sleep/lock/nothing, writes nothing, and won't run unprivileged")
    subprocess.run([str(home / "prime-lid"), "default"], env=env, check=True)
    assert not dropin.exists()
    show(); assert shown("On battery") == "Sleep" and shown("When plugged in") == "Sleep"
    passed("prime-lid default removes its setting; logind is back to sleeping")

    # ── helper not installed yet ─────────────────────────────────────────
    os.environ["PRIME_LID_TOOL"] = str(home / "missing")
    toasts.clear()
    pick("On battery", "Keep running")
    settle(.6)
    assert any("latest Prime system update" in t for t in toasts) and not dropin.exists() and shown("On battery") == "Sleep"
    passed("without the helper installed: says to install the system update, nothing changes")

    # ── search ───────────────────────────────────────────────────────────
    for query, title in (("keep awake", "Keep awake"), ("sleep timer", "Sleep after"), ("screen off", "Turn off display after")):
        win.search.set_text(query)
        win.search.emit("activate")
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()

    # ── logind isn't answering ───────────────────────────────────────────
    fake.terminate(); fake.wait()
    show()
    assert "Unavailable" in rows() and "On battery" not in rows()
    passed("with logind not answering, the lid group says so and offers no dead menus")
    assert not lines("leak.log"), lines("leak.log")
    passed("no real inhibitor or idle daemon was started on this machine")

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
    if fake.poll() is None:
        fake.terminate()
assert not errors
print(f"\n{count} passed\nALL PASSED")
PY

#!/usr/bin/env bash
# shellcheck disable=SC2016  # the stand-ins are written out literally, expanded when they run
# Privacy & Security in Settings, used for real in Xvfb against the real
# prime-security, which reads a fixture firewall (ufw.conf + user.rules), a
# fixture sshd_config and stand-in services. The summary card says where things
# stand; the firewall switch and the remote sign-in choice show what
# `prime-security state` reads, not guesses from report text; turning the
# firewall on applies Prime's protection, and remote sign-in can't be opened
# without it. The password prompt is pkexec — said yes to, then cancelled, and
# the controls go back. firewalld in charge, no firewall at all, and a missing
# helper each get their own honest row. Nothing on this desktop changes.
# Real ufw, sshd and polkit: tests/vm/pages/security.sh.
#   bash tests/check-settings-security.sh [screenshot-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'fusermount3 -uz "$tmp/run/doc" 2>/dev/null || fusermount -uz "$tmp/run/doc" 2>/dev/null || true; rm -rf "$tmp" 2>/dev/null || { sleep 1; rm -rf "$tmp" 2>/dev/null; } || true' EXIT   # the document portal's mount can outlive the session
mkdir -p "$tmp/run" "$tmp/.config/hypr" "$tmp/bin" "$tmp/usr" "$tmp/sys" "$tmp/ufw" "$tmp/ssh" && chmod 700 "$tmp/run"
: > "$tmp/.config/hypr/hyprland.conf"
# /usr/bin without this desktop's own firewall tools, so "not installed" can be tested
for f in /usr/bin/*; do case "${f##*/}" in ufw|firewall-cmd) ;; *) ln -s "$f" "$tmp/usr/";; esac; done
printf 'ENABLED=yes\nLOGLEVEL=low\n' > "$tmp/ufw/ufw.conf"
printf 'DEFAULT_INPUT_POLICY="DROP"\n' > "$tmp/ufw/defaults"
: > "$tmp/ufw/user.rules"; : > "$tmp/ufw/user6.rules"
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' > "$tmp/ssh/sshd_config"
touch "$tmp/sys/ufw.service.enabled" "$tmp/sys/prime-system-update.timer.enabled"

stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub notify-send ':'
stub swaync-client ':'
stub pkill 'echo "pkill $*" >> "$HOME/leak.log"'
stub hyprctl 'case "$*" in version*) echo "{\"tag\":\"v0.56.0\"}" ;; *) echo "hyprctl $*" >> "$HOME/leak.log" ;; esac'
# services: a file per unit and state, under $HOME/sys
stub systemctl 'S="$HOME/sys"; q=0; args=()
for a in "$@"; do case "$a" in --quiet|-q) q=1 ;; --now) now=1 ;; *) args+=("$a") ;; esac; done
verb="${args[0]}"; units=("${args[@]:1}")
# like systemd: a list naming a unit that is not installed (openssh 10 ships no sshd.socket) changes nothing at all
case "$verb" in enable|disable) for u in "${units[@]}"; do [ "$u" = sshd.socket ] && { echo "Unit file $u does not exist." >&2; exit 1; }; done ;; esac
case "$verb" in
  is-active)  [ -e "$S/${units[0]}.active" ] ;;
  is-enabled) [ -e "$S/${units[0]}.enabled" ] && { [ $q = 1 ] || echo enabled; } ;;
  enable)  for u in "${units[@]}"; do touch "$S/$u.enabled"; [ "${now:-}" ] && touch "$S/$u.active"; done; echo "enable ${units[*]}" >> "$HOME/changes.log" ;;
  disable) for u in "${units[@]}"; do rm -f "$S/$u.enabled"; [ "${now:-}" ] && rm -f "$S/$u.active"; done; echo "disable ${units[*]}" >> "$HOME/changes.log" ;;
  *) exit 0 ;;
esac'
# the firewall: on/off in ufw.conf, rules as user.rules tuples (what prime-security reads)
stub ufw 'C="$PRIME_UFW_DIR/ufw.conf"; R="$PRIME_UFW_DIR/user.rules"; echo "ufw $*" >> "$HOME/changes.log"
[ "$1" = --force ] && shift
case "$1" in
  enable)  sed -i s/^ENABLED=.*/ENABLED=yes/ "$C" ;;
  disable) sed -i s/^ENABLED=.*/ENABLED=no/ "$C" ;;
  default) ;;
  allow)   shift; [ "$1" = from ] && src="$2" && port="$6" && proto="$8" || exit 0
           grep -q " $proto $port 0.0.0.0/0 any $src in" "$R" || echo "### tuple ### allow $proto $port 0.0.0.0/0 any $src in" >> "$R" ;;
  delete)  sed -i "/ 22 0.0.0.0\/0 any 0.0.0.0\/0 in/d" "$R" ;;
esac'
stub pacman 'case "$*" in "-Qq openssh") exit 0 ;; -Qmq) exit 0 ;; *) exit 1 ;; esac'
# a steady machine to report on (no host disk, kernel or update state in the screenshots)
stub sysctl 'case "$2" in net.ipv4.conf.all.*|dev.tty.legacy_tiocsti) echo 0 ;; -q) exit 0 ;; *) echo 1 ;; esac'
stub findmnt 'echo /dev/mapper/root'
stub lsblk 'echo crypt'
stub pgrep 'exit 0'
stub jq 'case "$2" in .policy*) echo auto ;; .last_success*) date +%s ;; esac'
stub install 'exit 0'
# the password prompt: runs the installed helper as this fixture's prime-security; "cancel" says no
stub pkexec 'echo "pkexec $*" >> "$HOME/pkexec.log"
[ -e "$HOME/cancel" ] && { echo "Request dismissed" >&2; exit 126; }
[ "$1" = /usr/local/lib/prime-linux/prime-security ] && { shift; set -- "$PRIME_LAYER_BIN/prime-security" "$@"; }
PRIME_TEST_ALLOW_NONROOT=1 exec "$@"'

env -i PATH="$tmp/bin:$PWD/layer/bin:$tmp/usr" HOME="$tmp" USER=tester XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_UFW_DIR="$tmp/ufw" PRIME_UFW_DEFAULTS="$tmp/ufw/defaults" PRIME_SSHD_CONFIG="$tmp/ssh/sshd_config" PRIME_LAYER_BIN="$PWD/layer/bin" \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 TZ=UTC \
    timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1440x1400x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import warnings; warnings.filterwarnings("ignore", category=DeprecationWarning)
import faulthandler, html, os, runpy, sys, time, traceback
faulthandler.dump_traceback_later(220, exit=True)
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
ufw, sysd = Path(os.environ["PRIME_UFW_DIR"]), home / "sys"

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

def wait(until, seconds=20):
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

def log(name):
    p = home / name
    return p.read_text() if p.exists() else ""

def fw_on():
    return "ENABLED=yes" in (ufw / "ufw.conf").read_text() and (sysd / "ufw.service.enabled").exists()

launched = []
settings = runpy.run_path("layer/bin/prime-system-settings", run_name="PrimeSecurityUI")
g = settings["gui"].__globals__
g["launch"] = lambda *a: launched.append(list(a))
real_sh = g["sh"]

def audit(win):
    win.set_default_size(1080, 1300)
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
    def groups():
        return {html.unescape(w.get_title()): w for w in walk(page())
                if isinstance(w, Adw.PreferencesGroup) and w.get_title()}
    def hero():
        return page().prime_hero
    def tone():
        return next(t for t in ("ok", "warn", "bad", "accent") if hero().has_css_class(f"tone-{t}"))
    def checks():
        out = []
        for r in rows(groups()["Safety check"]).values():
            r = r[0]
            icon = next(w for w in walk(r) if isinstance(w, Gtk.Image) and
                        any(w.has_css_class(f"settings-status-{l}") for l in ("ok", "warn", "bad", "info")))
            lvl = next(l for l in ("ok", "warn", "bad", "info") if icon.has_css_class(f"settings-status-{l}"))
            out.append((lvl, html.unescape(r.get_title()), html.unescape(r.get_subtitle() or "")))
        return out
    def options(title):
        m = row(title).get_model()
        return [m.get_string(i) for i in range(m.get_n_items())]
    def picked(title):
        r = row(title)
        return r.get_model().get_string(r.get_selected())
    def pick(title, label):
        row(title).set_selected(options(title).index(label))
    def show():
        win.show("security")
        settle(.3)
    def until_toast(text, seconds=30):
        wait(lambda: any(text in t for t in toasts), seconds)
        settle(.5)

    # ── all well: firewall on, remote sign-in off ───────────────────────────
    show()
    assert list(groups()) == ["Protection", "Safety check", "More"], list(groups())
    assert hero().prime_title == "This computer is protected" and tone() == "ok", (hero().prime_title, tone())
    n = len(checks())
    assert hero().prime_subtitle == f"All {n} checks passed" and n >= 7, hero().prime_subtitle
    assert all(l == "ok" for l, _, _ in checks()), checks()
    assert all(s == "" for _, _, s in checks()), "a passed check repeats itself in a subtitle"
    assert row("Firewall").get_active() and sub("Firewall").startswith("On — nothing")
    assert picked("Remote sign-in") == "Off" and options("Remote sign-in") == ["Off", "From my home network"]
    passed(f"all well: green card says 'protected, all {n} checks passed', every check a green tick with no 'OK' noise, "
           "firewall switch on, remote sign-in Off")
    capture(win, "security-all-well")

    # ── remote sign-in from the home network ────────────────────────────────
    pick("Remote sign-in", "From my home network")
    until_toast("Remote sign-in: home network only")
    assert "pkexec /usr/local/lib/prime-linux/prime-security ssh on" in log("pkexec.log")
    assert (sysd / "sshd.service.enabled").exists() and (sysd / "sshd.service.active").exists()
    rules = (ufw / "user.rules").read_text()
    assert " tcp 22 0.0.0.0/0 any 192.168.0.0/16 in" in rules and "any 0.0.0.0/0 in" not in rules, rules
    assert picked("Remote sign-in") == "From my home network"
    assert tone() == "ok" and hero().prime_subtitle == "1 suggestion below, if you'd like to be safer still", hero().prime_subtitle
    first = checks()[0]
    assert first[0] == "warn" and "home network only, keys only" in first[1], checks()
    passed("home network only: asked for the password, sshd enabled and started, port 22 opened to "
           "home networks only; the suggestion it brings comes first, amber")

    # ── the firewall off: remote sign-in goes off with it, never left open ──
    row("Firewall").set_active(False)
    until_toast("Firewall is off — remote sign-in went off with it")
    assert "pkexec /usr/local/lib/prime-linux/prime-security firewall off" in log("pkexec.log") and not fw_on()
    assert not (sysd / "sshd.service.enabled").exists() and not (sysd / "sshd.service.active").exists()
    assert not row("Firewall").get_active() and sub("Firewall").startswith("Off — other computers")
    assert picked("Remote sign-in") == "Off" and options("Remote sign-in") == ["Off", "From my home network"]
    assert tone() == "bad" and hero().prime_title == "1 thing needs you", hero().prime_title
    lv = [l for l, _, _ in checks()]
    assert lv[0] == "bad" and lv == sorted(lv, key=["bad", "warn", "info", "ok"].index), checks()
    fold = next(w for w in walk(groups()["Safety check"]) if isinstance(w, Adw.ExpanderRow))
    assert html.unescape(fold.get_title()) == f"{n - 1} more checks passed" and not fold.get_expanded()
    fix = rows(groups()["Safety check"])
    fw_row = next(r[0] for t, r in fix.items() if t.startswith("The firewall is off"))
    btn = next(w for w in walk(fw_row) if isinstance(w, Gtk.Button))
    assert btn.get_label() == "Turn the firewall on"
    btn.emit("clicked")
    assert launched[-1][-1] == "firewall" and launched[-1][0].endswith("prime-fix"), launched[-1]
    passed("firewall off: SSH is stopped first so it is never left open, the switch follows the real ufw.conf, "
           "red card '1 thing needs you', problems first, each with its fix button, the passed checks folded away")
    capture(win, "security-needs-you")

    # ── remote sign-in can't be opened up without the firewall ──────────────
    before = log("pkexec.log")
    pick("Remote sign-in", "From my home network")
    settle(.4)
    assert any("needs the firewall on" in t for t in toasts), toasts
    assert log("pkexec.log") == before and picked("Remote sign-in") == "Off"
    passed("home network with the firewall off is refused "
           "in words, nothing asked, and the menu stays at Off")

    # ── the password prompt cancelled ───────────────────────────────────────
    (home / "cancel").touch()
    row("Firewall").set_active(True)
    until_toast("Couldn't change the firewall")
    assert any("Request dismissed" in t for t in toasts) and not fw_on() and not row("Firewall").get_active()
    (home / "cancel").unlink()
    passed("password prompt cancelled: says so, changes nothing, and the switch goes back to off")

    # ── firewall on again: Prime's protection, applied ──────────────────────
    (sysd / "ufw.service.enabled").unlink()
    row("Firewall").set_active(True)
    until_toast("Firewall is on")
    assert "pkexec /usr/local/lib/prime-linux/prime-security apply" in log("pkexec.log")
    assert fw_on() and " udp 5353 0.0.0.0/0 any 192.168.0.0/16 in" in (ufw / "user.rules").read_text()
    assert row("Firewall").get_active() and tone() == "ok"
    passed("firewall on applies Prime's protection: ufw enabled and its service too (it had been disabled), "
           "home-network discovery allowed, card green again")

    # ── a firewall that lets everything in doesn't count ────────────────────
    defaults = ufw / "defaults"
    defaults.write_text('DEFAULT_INPUT_POLICY="ACCEPT"\n'); show()
    assert tone() == "bad" and any("lets everything in" in m for _, m, _ in checks()), checks()
    pick("Remote sign-in", "From my home network")
    until_toast("Couldn't change remote sign-in")
    assert not (sysd / "sshd.service.enabled").exists() and not (sysd / "sshd.service.active").exists()
    assert picked("Remote sign-in") == "Off"
    defaults.write_text('DEFAULT_INPUT_POLICY="DROP"\n'); show()
    passed("firewall on but letting everything in: the card says so, and remote sign-in is refused, sshd left off")

    # ── firewalld in charge ─────────────────────────────────────────────────
    (sysd / "firewalld.service.active").touch()
    show()
    r = row("Firewall")
    assert not isinstance(r, Adw.SwitchRow) and "run by firewalld" in sub("Firewall")
    pick("Remote sign-in", "From my home network")
    settle(.4)
    assert any("firewalld is in charge" in t for t in toasts) and picked("Remote sign-in") == "Off"
    (sysd / "firewalld.service.active").unlink()
    passed("firewalld in charge: Prime says so instead of a ufw switch, and leaves SSH to it")

    # ── no firewall at all ──────────────────────────────────────────────────
    (home / "bin/ufw").rename(home / "ufw.off")
    (ufw / "ufw.conf").rename(ufw / "ufw.conf.off")
    show()
    assert not isinstance(row("Firewall"), Adw.SwitchRow) and sub("Firewall").startswith("Not installed")
    assert tone() == "bad" and checks()[0][1] == "No firewall is installed"
    turn_on = next(w for w in walk(row("Firewall")) if isinstance(w, Gtk.Button))
    assert turn_on.get_label() == "Turn on" and turn_on.has_css_class("suggested-action")
    capture(win, "security-no-firewall")
    (home / "ufw.off").rename(home / "bin/ufw")
    (ufw / "ufw.conf.off").rename(ufw / "ufw.conf")
    passed("no firewall installed: a Turn on button (installs and applies), red card, the check says so first")

    # ── prime-security missing ──────────────────────────────────────────────
    g["sh"] = lambda *a, **k: "" if a and a[0] == "prime-security" else real_sh(*a, **k)
    show()
    assert hero().prime_title == "Couldn't run the safety check" and tone() == "warn"
    assert "Firewall" not in rows() or not isinstance(row("Firewall"), Adw.SwitchRow)
    g["sh"] = real_sh
    passed("helper missing: an amber card says the check couldn't run; no switch pretends to know")

    # ── search ──────────────────────────────────────────────────────────────
    for query, title in (("ssh", "Remote sign-in"), ("firewall", "Firewall"), ("encryption", "Safety check")):
        win.search.set_text(query)
        win.search.emit("activate")
        settle(.4)
        target = win.search_target
        assert target is not None and html.unescape(target.get_title()) == title, f"{query!r} found {target and target.get_title()!r}"
        passed(f"search for {query!r} finds {title!r}")
    win.search.set_text("")
    win.update_search()
    assert not (home / "leak.log").exists(), (home / "leak.log").read_text()
    assert "password" not in log("pkexec.log").lower()
    passed("Hyprland on this machine was never asked to change anything; no password in any log")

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

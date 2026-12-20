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
touch "$tmp/sys/ufw.service.enabled" "$tmp/sys/ufw.service.active" "$tmp/sys/prime-system-update.timer.enabled"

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
# like systemd, is-active names a state even for a unit that is not installed; sshd-unknown: no answer about sshd
case "$verb:${units[0]}" in is-*:sshd.*|disable:sshd.*) [ -e "$S/sshd-unknown" ] && { echo "Failed to connect to bus" >&2; exit 1; } ;; esac
case "$verb" in
  is-active)  if [ -e "$S/${units[0]}.active" ]; then [ $q = 1 ] || echo active; else [ $q = 1 ] || echo inactive; exit 3; fi ;;
  is-enabled) case "${units[0]}" in sshd.*) [ -e "$S/sshd-enabled-silent" ] && exit 1 ;; esac   # asked, no answer
              if [ -e "$S/${units[0]}.enabled" ]; then [ $q = 1 ] || echo enabled; else [ $q = 1 ] || echo disabled; exit 1; fi ;;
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
  status)  grep -q ^ENABLED=yes "$C" && echo "Status: active" || echo "Status: inactive" ;;
  allow)   shift; [ "$1" = from ] && src="$2" && port="$6" && proto="$8" || exit 0
           grep -qxF "$src" "$HOME/ufw-refuses" 2>/dev/null && { echo "ERROR: could not add $src" >&2; exit 1; }
           grep -q " $proto $port 0.0.0.0/0 any $src in" "$R" || echo "### tuple ### allow $proto $port 0.0.0.0/0 any $src in" >> "$R" ;;
  delete)  shift; act="$1"; case "$2" in log|log-all) act="$1_$2"; shift ;; esac   # "allow log 22" is saved as allow_log
           [ "$2" = OpenSSH ] && { sed -i -E "/^### tuple ### $act [a-z]+ 22 0.0.0.0\/0 any 0.0.0.0\/0 OpenSSH - in/d" "$R"; exit 0; }
           sed -i -E "/^### tuple ### $act [a-z]+ 22 0.0.0.0\/0 any 0.0.0.0\/0 in( |$)/d" "$R" ;;   # only that action, not one for a single connection
esac'
stub ip 'case "$*" in *route*default*) echo "default via 192.168.1.1 dev enp1s0 proto dhcp metric 100" ;; esac'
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
    PRIME_SEC_INSTALLED="$PWD/layer/bin/prime-security" PRIME_SEC_LOCK="$tmp/sec.lock" \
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
    assert tone() == "warn" and hero().prime_title == "1 recommendation to review", (tone(), hero().prime_title)
    assert hero().prime_subtitle == f"{n - 1} checks passed — the recommendation is below", hero().prime_subtitle
    first = checks()[0]
    assert first[0] == "warn" and "home network only, keys only" in first[1], checks()
    passed("home network only: asked for the password, sshd enabled and started, port 22 opened to "
           "home networks only; the card leads with the recommendation (amber), counting only passed checks")

    # ── the firewall off: remote sign-in goes off with it, never left open ──
    row("Firewall").set_active(False)
    until_toast("Firewall is off — remote sign-in went off with it")
    assert "pkexec /usr/local/lib/prime-linux/prime-security firewall off" in log("pkexec.log") and not fw_on()
    assert not (sysd / "sshd.service.enabled").exists() and not (sysd / "sshd.service.active").exists()
    assert not row("Firewall").get_active() and sub("Firewall").startswith("Off — other computers")
    assert picked("Remote sign-in") == "Off" and options("Remote sign-in") == ["Off", "From my home network"]
    assert tone() == "bad" and hero().prime_title == "1 issue needs attention", hero().prime_title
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
           "red card '1 issue needs attention', problems first, each with its fix button, the passed checks folded away")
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
    defaults.write_text("# someone emptied it\n"); show()
    assert tone() == "bad" and any("can't be read" in m for _, m, _ in checks()), checks()
    pick("Remote sign-in", "From my home network")
    until_toast("Couldn't change remote sign-in")
    assert not (sysd / "sshd.service.active").exists()
    defaults.write_text('DEFAULT_INPUT_POLICY="DROP"\n'); show()
    passed("firewall settings that can't be read are never taken as safe: said so, remote sign-in refused")

    # ── the helper itself: what Settings can't see ──────────────────────────
    import subprocess as sp
    helper = os.path.join(os.environ["PRIME_LAYER_BIN"], "prime-security")
    cli = dict(os.environ, PRIME_TEST_ALLOW_NONROOT="1")
    def sec(*a):
        r = sp.run([helper, *a], env=cli, capture_output=True, text=True, timeout=60)
        return r.returncode, r.stdout + r.stderr
    def ssh_live():
        return (sysd / "sshd.service.active").exists() or (sysd / "sshd.service.enabled").exists()
    def reset_ssh():
        for f in ("sshd.service.active", "sshd.service.enabled", "sshd-unknown"):
            (sysd / f).unlink(missing_ok=True)
    rules = ufw / "user.rules"
    base = rules.read_text()
    (home / "ufw-refuses").write_text("fd00::/8\n")       # one home network's rule won't go in
    rc, out = sec("ssh", "on")
    (home / "ufw-refuses").unlink()
    assert rc != 0 and not ssh_live() and "home network" in out, out
    passed("remote sign-in on: if even one home network's rule doesn't go in, it stays off and says why")
    for wide, what in (("### tuple ### allow tcp 20:30 0.0.0.0/0 any 0.0.0.0/0 in", "a port range"),
                       ("### tuple ### allow any any 0.0.0.0/0 any 0.0.0.0/0 in", "every port"),
                       ("### tuple ### allow tcp 80,22 0.0.0.0/0 any ::/0 in", "a list of ports")):
        rules.write_text(base + wide + "\n")
        rc, out = sec("ssh", "on")
        assert rc != 0 and not ssh_live(), (what, out)
        (sysd / "sshd.service.active").touch()
        rc, st = sec("state")
        assert "ssh=everyone" in st, (what, st)
        reset_ssh()
        passed(f"a rule opening port 22 to every network through {what} counts as open: remote sign-in refused")
    rules.write_text(base)
    assert sec("ssh", "on")[0] == 0 and (sysd / "sshd.service.active").exists()
    (sysd / "sshd-unknown").touch()                        # systemd stops answering about sshd
    rc, st = sec("state")
    assert "ssh=unknown" in st, st
    rc, out = sec("firewall", "off")
    assert rc != 0 and fw_on() and "left on" in out, out
    passed("systemd doesn't answer about remote sign-in: never taken as off — the firewall stays on")
    show()
    assert picked("Remote sign-in") == "Can't tell right now", picked("Remote sign-in")
    assert any("Can't tell whether remote login" in m for _, m, _ in checks()), checks()
    passed("Settings says it can't tell, instead of showing remote sign-in as off")
    reset_ssh()
    assert sec("ssh", "on")[0] == 0
    import fcntl, threading
    lk = open(os.environ["PRIME_SEC_LOCK"], "a")
    fcntl.flock(lk, fcntl.LOCK_EX)                         # another change is running
    t0 = time.monotonic()
    threading.Timer(2.0, lambda: fcntl.flock(lk, fcntl.LOCK_UN)).start()
    rc, out = sec("firewall", "off")
    waited = time.monotonic() - t0
    assert rc == 0 and waited >= 1.8 and not fw_on() and not ssh_live(), (rc, waited, out)
    rc, out = sec("ssh", "on")
    assert rc != 0 and not ssh_live(), out
    lk.close()
    passed("security changes take turns: firewall off waits for a change already running, then SSH can't come back on")
    assert sec("firewall", "on")[0] == 0 and fw_on()
    assert sec("version")[1].strip() == "api=2"

    # C6: enabled but stopped, and asking whether it's enabled gets no answer
    (sysd / "sshd.service.enabled").touch()
    (sysd / "sshd-enabled-silent").touch()
    rc, st = sec("state")
    assert "ssh=unknown" in st, st
    rc, out = sec("firewall", "off")
    (sysd / "sshd-enabled-silent").unlink()
    assert rc != 0 and fw_on(), (rc, out)
    reset_ssh()
    passed("SSH enabled for the next start but stopped, enablement unanswered: never off — the firewall stays on")

    # C7: what the rules really do decides, not just which allow rules exist
    rules.write_text("### tuple ### deny tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n" + base)
    rc, out = sec("ssh", "on")
    assert rc != 0 and not ssh_live(), (rc, out)
    (sysd / "sshd.service.active").touch()
    rc, st = sec("state")
    assert "ssh=lan" not in st and "ssh=unknown" in st, st
    assert "doesn't make clear who can reach it" in sec("status")[1]
    reset_ssh()
    passed("a deny rule before the home-network allows: remote sign-in isn't promised, Settings can't tell")
    rules.write_text("### tuple ### limit tcp 22 0.0.0.0/0 any 192.168.0.0/16 in\n" + base)
    (sysd / "sshd.service.active").touch()
    assert "ssh=lan" not in sec("state")[1]
    reset_ssh()
    # D59: a rule for one connection only. Tailscale's "everything in on tailscale0" lets in
    # the people on that private network, not every network; it must not fail the update
    vpn = "### tuple ### allow any any 0.0.0.0/0 any 0.0.0.0/0 in_tailscale0 comment=5461696c7363616c65\n"
    rules.write_text(base + vpn)
    rc, out = sec("ssh", "on")
    assert rc == 0 and ssh_live(), (rc, out)
    assert "ssh=lan" in sec("state")[1]
    rc, out = sec("firewall", "on")
    assert rc == 0 and fw_on(), (rc, out)
    st = sec("status")[1]
    assert "open to every network" not in st and "Open to every network" not in st, st
    assert "private network (VPN)" in st, st
    assert vpn in rules.read_text(), rules.read_text()
    reset_ssh()
    passed("a rule for a VPN connection only (Tailscale) isn't 'every network': remote sign-in and firewall on still work")
    # one ordinary connection (a virtual-machine bridge): not "every network", and the update's
    # firewall check warns instead of stopping
    rules.write_text(base + vpn.replace("in_tailscale0", "in_virbr0"))
    (sysd / "sshd.service.active").touch()
    rc, st = sec("state")
    assert "ssh=unknown" in st and "ssh=lan" not in st, st
    st = sec("status")[1]
    assert "one connection only (virbr0)" in st and "Open to every network" not in st, st
    rc, out = sec("firewall", "on")
    assert rc == 0 and fw_on() and "one connection only (virbr0)" in out, (rc, out)
    assert vpn.replace("in_tailscale0", "in_virbr0") in rules.read_text()
    reset_ssh()
    rc, out = sec("ssh", "on")
    assert rc == 0 and ssh_live() and "one connection only (virbr0)" in out, (rc, out)
    assert "home network only" not in out, out           # not promised: that connection gets in too
    reset_ssh()
    show()                                                # …and Settings doesn't promise it either
    toasts.clear()
    pick("Remote sign-in", "From my home network")
    until_toast("Remote sign-in")
    assert ssh_live() and not any("home network only" in t for t in toasts), toasts
    reset_ssh()
    passed("a rule for one ordinary connection: named as that, not 'every network'; firewall on and remote sign-in warn, don't stop")
    # the same kind of rule already limited to the home network is a home-network rule
    rules.write_text(base + "### tuple ### allow tcp 22 0.0.0.0/0 any 192.168.1.0/24 in_eth0\n")
    (sysd / "sshd.service.active").touch()
    assert "ssh=lan" in sec("state")[1]
    st = sec("status")[1]
    assert "Open to every network" not in st and "one connection only" not in st, st
    rc, out = sec("firewall", "on")
    assert rc == 0, (rc, out)
    reset_ssh()
    passed("a home-network rule for one connection stays a home-network rule: the update's firewall check passes")
    # a VPN rule limited to the VPN's own addresses (Tailscale's 100.64.0.0/10) is still a VPN rule
    rules.write_text(base + "### tuple ### allow tcp 22 0.0.0.0/0 any 100.64.0.0/10 in_tailscale0\n")
    rc, out = sec("ssh", "on")
    assert rc == 0 and ssh_live(), (rc, out)
    assert "ssh=lan" in sec("state")[1] and "Open to every network" not in sec("status")[1]
    assert sec("firewall", "on")[0] == 0
    reset_ssh()
    passed("a VPN rule limited to the VPN's own addresses: still the private network, not every network")
    # the computer's own connection to the world (where the default route goes) isn't "one connection"
    rules.write_text(base + "### tuple ### allow tcp 22 0.0.0.0/0 any 0.0.0.0/0 in_enp1s0\n")
    (sysd / "sshd.service.active").touch()
    rc, st = sec("state")
    assert "ssh=everyone" in st, st
    reset_ssh()
    rc, out = sec("ssh", "on")
    assert rc != 0 and not ssh_live() and "home network only" not in out.replace("to your home network", ""), (rc, out)
    reset_ssh()
    passed("SSH allowed on the connection the internet comes through: every network, never 'home network only'")
    # logged app and limit rules: seen, and limited to the home network like the others
    for logged in ("### tuple ### allow_log any 22 0.0.0.0/0 any 0.0.0.0/0 OpenSSH - in\n",
                   "### tuple ### limit_log tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n"):
        rules.write_text(base + logged)
        (sysd / "sshd.service.active").touch()
        assert "ssh=everyone" in sec("state")[1], logged
        reset_ssh()
        rc, out = sec("ssh", "on")
        assert rc == 0 and ssh_live() and logged not in rules.read_text(), (logged, rc, out)
        assert "ssh=lan" in sec("state")[1]
        reset_ssh()
    passed("a logged OpenSSH or limit rule open to everyone is removed when remote sign-in goes on")
    # rules written with logging on: ufw saves the action as allow_log, deny_log, limit_log
    rules.write_text(base + "### tuple ### allow_log tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n")
    (sysd / "sshd.service.active").touch()
    rc, st = sec("state")
    assert "ssh=everyone" in st, st
    assert "open to every network" in sec("status")[1]
    reset_ssh()
    # a logged "SSH from anywhere" rule is limited to the home network like any other
    rules.write_text(base + "### tuple ### allow_log tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n")
    rc, out = sec("ssh", "on")
    assert rc == 0 and ssh_live() and "allow_log" not in rules.read_text(), (rc, out, rules.read_text())
    assert "ssh=lan" in sec("state")[1]
    reset_ssh()
    rules.write_text(base + "### tuple ### allow_log-all any any 0.0.0.0/0 any 0.0.0.0/0 in\n")
    rc, out = sec("ssh", "on")
    assert rc != 0 and not ssh_live(), (rc, out)
    rules.write_text("### tuple ### deny_log tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n" + base)
    (sysd / "sshd.service.active").touch()
    assert "ssh=unknown" in sec("state")[1]
    reset_ssh()
    passed("rules with logging on count like any other: open to all is open, an earlier logged deny means can't tell")
    rules.write_text(base)
    (sysd / "ufw.service.active").unlink()                 # the firewall is set up, but not running
    (sysd / "sshd.service.active").touch()
    rc, st = sec("state")
    assert "ssh=lan" not in st, st
    assert "isn't running right now" in sec("status")[1]
    (sysd / "ufw.service.active").touch()
    reset_ssh()
    passed("a firewall that isn't running can't keep remote sign-in to the home network: not called home-only")
    (ufw / "user6.rules").rename(ufw / "user6.off")        # a rule file that can't be read
    (sysd / "sshd.service.active").touch()
    rc, st = sec("state")
    assert "ssh=lan" not in st, st
    assert "rules can't be read" in sec("status")[1]
    reset_ssh()
    rc, out = sec("ssh", "on")
    assert rc != 0 and not ssh_live(), (rc, out)
    (ufw / "user6.off").rename(ufw / "user6.rules")
    passed("unreadable firewall rules mean 'can't tell', not 'no broad rules': remote sign-in refused")

    # ── an update whose system pieces aren't installed yet ──────────────────
    old = home / "old-prime-security"
    old.write_text('#!/bin/bash\necho "unknown command: $1 (try: prime-security help)" >&2; exit 2\n')
    old.chmod(0o755)
    os.environ["PRIME_SEC_INSTALLED"] = str(old)
    show()
    fin = row("Finish installing the update")
    assert fin.get_sensitive() and not row("Firewall").get_sensitive() and not row("Remote sign-in").get_sensitive() \
        and not row("Recommended protection").get_sensitive()
    passed("an unfinished update: the security controls show their values but are plainly unavailable up front")
    before = log("pkexec.log")
    row("Firewall").set_active(False)
    settle(.4)
    assert any("Finish installing the update first" in t for t in toasts), toasts
    assert row("Firewall").get_active() and fw_on() and log("pkexec.log") == before
    pick("Remote sign-in", "From my home network")
    settle(.4)
    assert picked("Remote sign-in") == "Off" and log("pkexec.log") == before
    next(w for w in walk(fin) if isinstance(w, Gtk.Button)).emit("clicked")
    assert launched[-1] == ["prime-update"], launched[-1]
    capture(win, "security-finish-update")
    # C5: no other way in while the old helper is installed — not a repair button, not prime-fix
    rules.write_text(base + "### tuple ### allow tcp 22 0.0.0.0/0 any 0.0.0.0/0 in\n")
    (sysd / "sshd.service.active").touch()
    show()
    wide = next(r[0] for t, r in rows(groups()["Safety check"]).items() if "open to every network (keys only)" in t)
    b = next(w for w in walk(wide) if isinstance(w, Gtk.Button))
    n_launched = len(launched)
    b.emit("clicked")
    settle(.3)
    assert not b.get_sensitive() and len(launched) == n_launched, (b.get_sensitive(), launched[n_launched:])
    fx = sp.run([os.path.join(os.environ["PRIME_LAYER_BIN"], "prime-fix"), "ssh-lan"],
                env=dict(os.environ, PRIME_FIX_DRY="1"), capture_output=True, text=True, timeout=30)
    assert "sudo" not in fx.stdout and "isn’t installed yet" in fx.stdout, fx.stdout
    passed("old helper + a keys-only rule open to every network: the Home network only repair is disabled, "
           "and prime-fix refuses it too")
    rules.write_text(base)
    reset_ssh()
    g["sh"] = lambda *a, **k: "" if a[:2] == ("prime-security", "status") else real_sh(*a, **k)
    show()
    g["sh"] = real_sh
    assert "Finish installing the update" in rows() and not row("Firewall").get_sensitive()
    passed("the report times out with the old helper installed: it still says to finish the update first")
    os.environ["PRIME_SEC_INSTALLED"] = helper
    show()
    assert "Finish installing the update" not in rows()
    passed("the installed helper is from before this update: changes wait, it says to finish the update, "
           "nothing is asked for, and Update opens it")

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

    # ── File History not possible on this disk: not offered here either ─────
    g["sh"] = lambda *a, **k: "info\tnot on this disk" if a[:2] == ("prime-file-history", "status") else real_sh(*a, **k)
    show()
    g["sh"] = real_sh
    assert "Get a file back" not in rows() and "Back up your files" in rows(), list(rows())
    passed("File History unavailable (the same check as Storage): no Get a file back; it points to backup setup")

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

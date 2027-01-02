#!/usr/bin/env bash
# The first login must never lock an account. On plain Arch sudo needs a password and
# three failed tries lock it for ten minutes (pam_faillock). hyprpm runs plain sudo, so
# the title-bar setup used to spend those three tries by itself (2027-01-01).
# A throwaway Arch container with the real sudo, PAM, pam_faillock and hyprpm, and a
# user whose sudo needs a password. Needs docker. Nothing touches this machine.
#
#   tests/lockout-in-container.sh            the login and timer paths
#   BUILD=1 tests/lockout-in-container.sh    also build the real title bars with one
#                                            password (downloads and compiles, minutes)
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NAME="prime-lockout-test-$$"
trap '[ "${KEEP:-0}" = 1 ] || docker rm -f "$NAME" "$NAME-base" >/dev/null 2>&1' EXIT
# the same image tests/install-in-container.sh keeps
BASE="prime-test-base:$(sha256sum "$REPO/os/arch/packages.txt" | cut -c1-12)"
if ! docker image inspect "$BASE" >/dev/null 2>&1; then
    echo "== building $BASE (one-time package download)"
    docker run -d --name "$NAME-base" archlinux:latest sleep infinity >/dev/null
    docker cp "$REPO/os/arch/packages.txt" "$NAME-base":/tmp/packages.txt
    docker exec "$NAME-base" bash -c 'pacman -Syu --noconfirm --needed sudo git $(grep -vE "^\s*(#|$)" /tmp/packages.txt) >/dev/null 2>&1; pacman -Q hyprland waybar >/dev/null'
    docker commit "$NAME-base" "$BASE" >/dev/null; docker rm -f "$NAME-base" >/dev/null
fi
docker run -d --name "$NAME" "$BASE" sleep infinity >/dev/null
docker cp "$REPO/layer" "$NAME":/opt/layer
docker exec -i "$NAME" bash <<'SETUP'
set -e
useradd -m -G wheel alex; echo 'alex:right-password' | chpasswd
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/wheel
chmod -R go+rX /opt/layer
install -d -m 700 -o alex -g alex /run/user/1000 /run/user/1000/hypr /run/user/1000/hypr/test
# what Prime's installer prepares: an empty folder for this account's plugins
install -d -m 755 /var/cache/hyprpm; install -d -m 700 -o alex -g alex /var/cache/hyprpm/alex
# the password box: answers with /tmp/answer, or cancels; and every time it opens is on record
cat > /opt/layer/bin/prime-askpass <<'A'
#!/bin/sh
echo asked >> /tmp/asked; cat /tmp/answer 2>/dev/null || exit 1
A
printf '#!/bin/sh\nexit 0\n' > /opt/layer/bin/prime-notify
# Hyprland's socket, for hyprctl and hyprpm: the version, and a list of loaded plugins
cat > /tmp/hyprland.py <<'P'
import json, os, socket, subprocess
ver = subprocess.run(["Hyprland", "--version-json"], capture_output=True, text=True).stdout
text = subprocess.run(["Hyprland", "--version"], capture_output=True, text=True).stdout
text += "\nVersion ABI string: %s\n" % json.loads(ver)["abiHash"]
s = socket.socket(socket.AF_UNIX); s.bind("/run/user/1000/hypr/test/.socket.sock"); s.listen(); loaded = []
while True:
    c, _ = s.accept(); q = c.recv(8192).decode(); flags, _, cmd = q.rpartition("/"); r = "ok"
    q = q.split("/", 1)[-1] if q.startswith(("/", "j/")) else q
    if "version" in q: r = ver if flags.startswith("j") else text
    elif "plugin load" in q or "plugins load" in q: loaded.append(q.split("load", 1)[1].strip())
    elif "list" in q: r = json.dumps([{"name": os.path.basename(p)[:-3]} for p in loaded]) if "j" in flags[:2] else "".join("Plugin %s by x\n" % os.path.basename(p)[:-3] for p in loaded) or "no plugins loaded"
    with open("/tmp/hypr.log", "a") as f: f.write(repr((flags, q, r[:80])) + "\n")
    c.sendall(r.encode()); c.close()
P
SETUP
alex() { docker exec -i -u alex -e HOME=/home/alex -e USER=alex -e XDG_RUNTIME_DIR=/run/user/1000 -e HYPRLAND_INSTANCE_SIGNATURE=test "$NAME" "$@"; }
docker exec -d -u alex "$NAME" python3 /tmp/hyprland.py; sleep 2
fail=0
ck() { if "${@:2}" >/dev/null 2>&1; then echo "PASS  $1"; else echo "FAIL  $1"; fail=$((fail + 1)); fi; }
tries() { docker exec "$NAME" faillock --user alex | grep -c ' V$' || true; }
reset() { docker exec "$NAME" bash -c 'faillock --user alex --reset; rm -f /tmp/asked /tmp/answer'; }
right_password() { alex bash -c 'echo right-password | sudo -S -k true'; }
T=/opt/layer/bin/prime-titlebars W=/opt/layer/bin/prime-hyprpm-doctor

echo "== the trap is real here"
ck "sudo needs a password and takes the right one" right_password
ck "it can't be used without asking" bash -c "! docker exec -u alex $NAME sudo -n true"
ck "asking sudo without asking (-n) isn't a try" test "$(tries)" = 0
for _ in 1 2 3; do alex hyprpm list >/dev/null 2>&1 || true; done
n=$(tries)
ck "plain hyprpm three times: $n failed tries" test "$n" -ge 3
ck "… and now the right password is refused" bash -c "! docker exec -i -u alex $NAME sudo -S -k true <<<right-password"
reset

echo "== Prime's login and timer paths"
for _ in 1 2 3; do alex "$T" >/dev/null 2>&1 || true; alex "$W" --if-version-changed >/dev/null 2>&1 || true; alex "$T" --rebuild >/dev/null 2>&1 || true; done
ck "three logins, timer runs and rebuilds: no failed try" test "$(tries)" = 0
alex rm -f /home/alex/.local/state/prime/titlebars-need-password
ck "the timer on its own isn't a failed service" alex "$W" --if-version-changed
ck "… nor a failed try" test "$(tries)" = 0
ck "the health check is left the note" alex test -e /home/alex/.local/state/prime/titlebars-need-password
for _ in 1 2 3; do alex bash -c '. /opt/layer/lib/hyprpm.sh; hyprpm_quiet list; hyprpm_quiet update' >/dev/null 2>&1 || true; done
ck "the real hyprpm, run Prime's way six times: no failed try" test "$(tries)" = 0
ck "nobody was asked for a password" bash -c "! docker exec $NAME test -e /tmp/asked"
ck "the right password still works" right_password

if [ "${BUILD:-0}" = 1 ]; then
    echo "== the person starts it"
    reset; alex "$T" --ask || true
    echo "INFO  one cancelled password box counts as $(tries) failed tries; it opened $(docker exec "$NAME" grep -c asked /tmp/asked) time(s)"
    reset; docker exec "$NAME" bash -c 'echo right-password > /tmp/answer; chmod 644 /tmp/answer'
    ck "the real title bars build" alex "$T" --ask
    ck "… with the password asked once" test "$(docker exec "$NAME" grep -c asked /tmp/asked)" = 1
    ck "… and no failed try" test "$(tries)" = 0
    ck "… the plugin is there" docker exec "$NAME" bash -c 'ls /var/cache/hyprpm/alex/*/hyprbars.so'
    [ "$fail" = 0 ] || docker exec "$NAME" bash -c 'tail -60 /home/alex/.local/state/prime/hyprpm.log; tail -20 /tmp/hypr.log'
fi
echo; [ "$fail" = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit "$fail"

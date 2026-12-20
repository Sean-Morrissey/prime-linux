#!/usr/bin/env bash
# shellcheck disable=SC2016  # guest commands are expanded in the guest
# Privacy & Security on a real Prime guest: the page is driven inside the
# signed-in Hyprland session against real ufw, real sshd and real pkexec (a
# polkit rule says yes or no — the guest has no one to type a password). The
# firewall off, refused, on again with Prime's protection; remote sign-in off
# (which cuts this script's SSH — the driver runs detached and turns it back on
# through the page) and on for the home network only. Disposable guest only.
#   PRIME_PAGES_GUEST=path/to/standard bash tests/vm/pages/security.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
G="${PRIME_PAGES_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"
"$G" ssh 'cat > /tmp/security-drive.py' < "$here/security-drive.py"
"$G" ssh 'pkill -f "^[^ ]*python3? [^ ]*prime-system-settings"; pkill -f "^python3 -B /tmp/security-drive"; sleep 1; rm -rf ~/sec-out
    export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
    export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)
    ~/.local/share/prime-linux/layer/bin/prime-hypr dispatch exec "bash -c \"python3 -B /tmp/security-drive.py >/tmp/sec-drive.log 2>&1\"" >/dev/null'
for _ in $(seq 120); do
    sleep 5
    "$G" ssh 'grep -q "^DONE" ~/sec-out/results.txt 2>/dev/null' 2>/dev/null && break
done
"$G" ssh 'cat ~/sec-out/results.txt' | tee "$out/security-results.txt"
"$G" ssh 'cd ~/sec-out && tar -c *.png' | tar -x -C "$out"
grep -q '^DONE 0$' "$out/security-results.txt" && ! grep -q '^FAIL' "$out/security-results.txt"

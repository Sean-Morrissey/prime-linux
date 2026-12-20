#!/usr/bin/env bash
# shellcheck disable=SC2016  # guest commands are expanded in the guest
# Printers on a real Prime guest: the page is driven inside the signed-in
# Hyprland session against real CUPS and Avahi, with CUPS's ippeveprinter as the
# network printer. Printer finding switched on through pkexec (a polkit rule
# says yes); the printer found, added, made the default, sent a test page that
# arrives, and removed. Disposable guest only.
#   PRIME_PAGES_GUEST=path/to/standard bash tests/vm/pages/printers.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
G="${PRIME_PAGES_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"
"$G" ssh 'cat > /tmp/printers-drive.py' < "$here/printers-drive.py"
"$G" ssh 'pkill -f "^[^ ]*python3? [^ ]*prime-system-settings"; pkill -f "^python3 -B /tmp/printers-drive"; sleep 1; rm -rf ~/printers-out
    export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
    export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)
    ~/.local/share/prime-linux/layer/bin/prime-hypr dispatch exec "bash -c \"python3 -B /tmp/printers-drive.py >/tmp/printers-drive.log 2>&1\"" >/dev/null'
for _ in $(seq 120); do
    sleep 5
    "$G" ssh 'grep -q "^DONE" ~/printers-out/results.txt 2>/dev/null' 2>/dev/null && break
done
"$G" ssh 'cat ~/printers-out/results.txt' | tee "$out/printers-results.txt"
"$G" ssh 'cd ~/printers-out && tar -c *.png' | tar -x -C "$out"
grep -q '^DONE 0$' "$out/printers-results.txt" && ! grep -q "^FAIL" "$out/printers-results.txt"

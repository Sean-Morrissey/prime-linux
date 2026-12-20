#!/usr/bin/env bash
# Real hypridle, hyprlock, logind, polkit, sleep and wake: proof of Settings ›
# Power & Battery. A disposable guest layered on a read-only Arch cloud image runs
# a real Wayland session (sway, headless); the idle timers are the hypridle.conf
# the Settings toolbox writes; the guest really goes to sleep (ACPI S3) and is
# woken from the QEMU monitor. Locking before sleep needs Hyprland: hyprland.sh.
# Nothing on this machine changes.
#   bash tests/vm/power/run.sh        results in tests/vm/.work/power/
# Needs QEMU/KVM, xorriso, socat, ssh and PRIME_VM_BASE (default ~/VMs/prime/arch-cloud.qcow2).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../../.." && pwd)"
base="${PRIME_VM_BASE:-$HOME/VMs/prime/arch-cloud.qcow2}"
vm="${PRIME_POWER_VM_DIR:-$HOME/VMs/prime-power}"; port="${PRIME_POWER_VM_PORT:-2228}"
out="$repo/tests/vm/.work/power"; mkdir -p "$vm/seed" "$out"
[ -f "$vm/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C prime-power-vm -f "$vm/id_ed25519"
printf 'instance-id: prime-power-1\nlocal-hostname: prime-power\n' > "$vm/seed/meta-data"
printf '#cloud-config\nusers:\n  - name: tester\n    gecos: Example Owner\n    groups: [wheel]\n    sudo: "ALL=(ALL) NOPASSWD:ALL"\n    shell: /bin/bash\n    ssh_authorized_keys:\n      - %s\nssh_pwauth: false\n' \
    "$(cat "$vm/id_ed25519.pub")" > "$vm/seed/user-data"
xorriso -as mkisofs -output "$vm/seed.iso" -volid cidata -joliet -rock "$vm/seed/user-data" "$vm/seed/meta-data" >/dev/null 2>&1
rm -f "$vm/disk.qcow2"; qemu-img create -q -f qcow2 -F qcow2 -b "$base" "$vm/disk.qcow2" 24G
mon="$vm/monitor.sock"
boot() {
    rm -f "$mon"
    # ICH9-LPC.disable_s3=0: the guest can really suspend to RAM; the monitor wakes it
    qemu-system-x86_64 -enable-kvm -cpu host -machine q35 -smp 4 -m 4096 -global ICH9-LPC.disable_s3=0 \
        -drive "file=$vm/disk.qcow2,if=virtio,cache=writeback" -drive "file=$vm/seed.iso,media=cdrom,readonly=on" \
        -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$port-:22" -device virtio-net-pci,netdev=n0 \
        -monitor "unix:$mon,server=on,wait=off" \
        -display none -serial "file:$vm/serial.log" -pidfile "$vm/qemu.pid" -daemonize
}
monitor() { echo "$1" | socat - "UNIX-CONNECT:$mon"; }
# "running", or "suspended" (HMP says "paused (suspended)")
status() { local s; s=$(monitor "info status"); if [[ $s == *suspended* ]]; then echo suspended; else echo running; fi; }
g() { ssh -q -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 \
        -o ServerAliveInterval=0 -i "$vm/id_ed25519" -p "$port" tester@127.0.0.1 "$@"; }
up() { for _ in $(seq 60); do g true 2>/dev/null && return 0; sleep 5; done; echo "guest didn't come up"; exit 1; }
reboot_guest() { g 'sudo systemctl reboot' || true; sleep 20; up; }
trap 'kill "$(cat "$vm/qemu.pid" 2>/dev/null)" 2>/dev/null || true' EXIT
boot; up
(cd "$repo" && git ls-files -co --exclude-standard -z | tar --null -T - --transform 's,^,prime/,' -c) | g 'rm -rf ~/prime && tar -x -C ~'
g 'bash -s' < "$here/guest-setup.sh"
reboot_guest                       # a new kernel from the upgrade; NetworkManager takes over the network
g 'cat > ~/session.sh' < "$here/session.sh"; g 'cat > ~/steps.sh' < "$here/steps.sh"
session() {   # one ssh login held open: the logind session the desktop runs in
    g 'rm -f ~/ctl/session; exec bash ~/session.sh' >/dev/null 2>&1 &
    for _ in $(seq 50); do g 'test -s ~/ctl/session' && return 0; sleep .5; done; echo "no session"; exit 1
}
step() { g "bash ~/steps.sh $1"; }
# The guest goes to sleep by itself (or is sent there); wait for that, then wake it like a key press.
sleep_and_wake() {
    for _ in $(seq "${1:-60}"); do [ "$(status)" = suspended ] && break; sleep 1; done
    if [ "$(status)" != suspended ]; then echo "FAIL  the guest never went to sleep" | tee -a "$out/host.txt"; return 1; fi
    echo "PASS  the guest really went to sleep (QEMU: suspended)" | tee -a "$out/host.txt"
    sleep 5; monitor system_wakeup >/dev/null
    for _ in $(seq 30); do [ "$(status)" = running ] && break; sleep 1; done
    sleep 3
}
: > "$out/host.txt"
session
# PRIME_POWER_VM_DEBUG=1: stop here and leave the guest running (ssh -p $port, monitor at $mon)
[ -z "${PRIME_POWER_VM_DEBUG:-}" ] || { trap - EXIT; echo "guest left running"; exit 0; }
rc=0
step lock-timer || rc=1
step keep-awake || rc=1
step sleep-now                     # Sleep from the power menu, with Keep awake still on
sleep_and_wake 30 || rc=1
step after-wake || rc=1
# ("Sleep after" sleeping by itself, and locking first, is proven under Hyprland: hyprland.sh)
step lid || rc=1
reboot_guest
step after-reboot || rc=1
g 'cat ~/results.txt' > "$out/results.txt"; cat "$out/host.txt" >> "$out/results.txt"
cat "$out/results.txt"
grep -q '^FAIL' "$out/results.txt" && rc=1
echo "results in $out"
exit "$rc"

#!/usr/bin/env bash
# Real NetworkManager proof of Settings › Wi-Fi on simulated radios (mac80211_hwsim).
# Disposable guest layered on a read-only Arch cloud image; nothing on this machine changes.
#   bash tests/vm/wifi-hwsim/run.sh        results in tests/vm/.work/wifi-hwsim/
# Needs QEMU/KVM, xorriso, ssh and PRIME_VM_BASE (default ~/VMs/prime/arch-cloud.qcow2).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../../.." && pwd)"
base="${PRIME_VM_BASE:-$HOME/VMs/prime/arch-cloud.qcow2}"
vm="${PRIME_WIFI_VM_DIR:-$HOME/VMs/prime-wifi}"; port="${PRIME_WIFI_VM_PORT:-2223}"
out="$repo/tests/vm/.work/wifi-hwsim"; mkdir -p "$vm/seed" "$out"
[ -f "$vm/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C prime-wifi-vm -f "$vm/id_ed25519"
printf 'instance-id: prime-wifi-1\nlocal-hostname: prime-wifi\n' > "$vm/seed/meta-data"
printf '#cloud-config\nusers:\n  - name: tester\n    groups: [wheel]\n    sudo: "ALL=(ALL) NOPASSWD:ALL"\n    shell: /bin/bash\n    ssh_authorized_keys:\n      - %s\nssh_pwauth: false\n' \
    "$(cat "$vm/id_ed25519.pub")" > "$vm/seed/user-data"
xorriso -as mkisofs -output "$vm/seed.iso" -volid cidata -joliet -rock "$vm/seed/user-data" "$vm/seed/meta-data" >/dev/null 2>&1
rm -f "$vm/disk.qcow2"; qemu-img create -q -f qcow2 -F qcow2 -b "$base" "$vm/disk.qcow2" 24G
boot() {
    qemu-system-x86_64 -enable-kvm -cpu host -machine q35 -smp 4 -m 4096 \
        -drive "file=$vm/disk.qcow2,if=virtio,cache=writeback" -drive "file=$vm/seed.iso,media=cdrom,readonly=on" \
        -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$port-:22" -device virtio-net-pci,netdev=n0 \
        -display none -serial "file:$vm/serial.log" -pidfile "$vm/qemu.pid" -daemonize
}
g() { ssh -q -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 \
        -i "$vm/id_ed25519" -p "$port" tester@127.0.0.1 "$@"; }
up() { for _ in $(seq 60); do g true 2>/dev/null && return 0; sleep 5; done; echo "guest didn't come up"; exit 1; }
reboot_guest() { g 'sudo systemctl reboot' || true; sleep 20; up; }
trap 'kill "$(cat "$vm/qemu.pid" 2>/dev/null)" 2>/dev/null || true' EXIT
boot; up
g 'bash -s' < "$here/guest-setup.sh"
reboot_guest
git -C "$repo" archive --format=tar --prefix=prime/ HEAD | g 'rm -rf ~/prime && tar -x -C ~'
g 'cat > ~/drive.py' < "$here/drive.py"
drive() {
    g "cd ~ && GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
       timeout 900 dbus-run-session -- xvfb-run -a -s '-screen 0 1440x1200x24' python3 -B drive.py ~/prime ~/out $1"
}
# Sample every nmcli command line during the run: none may carry a password.
g 'touch ~/watching; nohup bash -c ": > ~/nmcli-args; while [ -e ~/watching ]; do ps -C nmcli -o args= >> ~/nmcli-args; sleep 0.1; done" >/dev/null 2>&1 &'
rc=0
drive before || rc=1
g 'rm -f ~/watching; ! grep -qE "first-pass-1|second-pass-3|hidden-pass-2|not-the-pass-9" ~/nmcli-args' || { echo "password on an nmcli command line"; rc=1; }
reboot_guest
drive after || rc=1
g 'cd ~/out && tar -c results-*.json nm-run.log *.png' | tar -x -C "$out"
echo "results and screenshots in $out (vm-hotspot.png shows the guest's generated hotspot password: keep it local)"
exit "$rc"

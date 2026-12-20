#!/usr/bin/env bash
# Real AccountsService + polkit proof of Settings › Users & Accounts.
# Disposable guest layered on a read-only Arch cloud image; nothing on this machine changes.
#   bash tests/vm/accounts/run.sh        results in tests/vm/.work/accounts/
# Needs QEMU/KVM, xorriso, ssh and PRIME_VM_BASE (default ~/VMs/prime/arch-cloud.qcow2).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../../.." && pwd)"
base="${PRIME_VM_BASE:-$HOME/VMs/prime/arch-cloud.qcow2}"
vm="${PRIME_ACCOUNTS_VM_DIR:-$HOME/VMs/prime-accounts}"; port="${PRIME_ACCOUNTS_VM_PORT:-2224}"
out="$repo/tests/vm/.work/accounts"; mkdir -p "$vm/seed" "$out"
[ -f "$vm/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C prime-accounts-vm -f "$vm/id_ed25519"
printf 'instance-id: prime-accounts-1\nlocal-hostname: prime-accounts\n' > "$vm/seed/meta-data"
printf '#cloud-config\nusers:\n  - name: tester\n    gecos: Example Owner\n    groups: [wheel]\n    sudo: "ALL=(ALL) NOPASSWD:ALL"\n    shell: /bin/bash\n    ssh_authorized_keys:\n      - %s\nssh_pwauth: false\n' \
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
git -C "$repo" archive --format=tar --prefix=prime/ HEAD | g 'rm -rf ~/prime && tar -x -C ~'
# Uncommitted work is what is under test, so overlay the working tree's Settings.
g 'cat > ~/prime/layer/bin/prime-system-settings' < "$repo/layer/bin/prime-system-settings"
g 'cat > ~/drive.py' < "$here/drive.py"
drive() {
    g "cd ~ && GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
       timeout 900 dbus-run-session -- xvfb-run -a -s '-screen 0 1440x1200x24' python3 -B drive.py ~/prime ~/out $1"
}
rc=0
drive before || rc=1
reboot_guest
drive after || rc=1
g 'cd ~/out && tar -c results-*.json *.png' | tar -x -C "$out"
echo "results and screenshots in $out"
exit "$rc"

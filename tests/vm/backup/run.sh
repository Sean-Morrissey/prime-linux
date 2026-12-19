#!/usr/bin/env bash
# Real USB drives, udisks2 and a real hot-unplug: proof of Settings › Storage & Backup
# (prime-backup, which the Settings page drives). Disposable guest layered on a
# read-only Arch cloud image; two USB sticks (ext4 and exFAT) are plugged into its
# USB controller and pulled out mid-backup from the QEMU monitor. Nothing on this machine changes.
#   bash tests/vm/backup/run.sh        results in tests/vm/.work/backup/
# Needs QEMU/KVM, xorriso, socat, ssh and PRIME_VM_BASE (default ~/VMs/prime/arch-cloud.qcow2).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../../.." && pwd)"
base="${PRIME_VM_BASE:-$HOME/VMs/prime/arch-cloud.qcow2}"
vm="${PRIME_BACKUP_VM_DIR:-$HOME/VMs/prime-backup}"; port="${PRIME_BACKUP_VM_PORT:-2227}"
out="$repo/tests/vm/.work/backup"; mkdir -p "$vm/seed" "$out"
[ -f "$vm/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C prime-backup-vm -f "$vm/id_ed25519"
printf 'instance-id: prime-backup-1\nlocal-hostname: prime-backup\n' > "$vm/seed/meta-data"
printf '#cloud-config\nusers:\n  - name: tester\n    gecos: Example Owner\n    groups: [wheel]\n    sudo: "ALL=(ALL) NOPASSWD:ALL"\n    shell: /bin/bash\n    ssh_authorized_keys:\n      - %s\nssh_pwauth: false\n' \
    "$(cat "$vm/id_ed25519.pub")" > "$vm/seed/user-data"
xorriso -as mkisofs -output "$vm/seed.iso" -volid cidata -joliet -rock "$vm/seed/user-data" "$vm/seed/meta-data" >/dev/null 2>&1
rm -f "$vm/disk.qcow2" "$vm/ext4.img" "$vm/exfat.img"
qemu-img create -q -f qcow2 -F qcow2 -b "$base" "$vm/disk.qcow2" 24G
qemu-img create -q -f raw "$vm/ext4.img" 1G; qemu-img create -q -f raw "$vm/exfat.img" 1G
mon="$vm/monitor.sock"
boot() {
    rm -f "$mon"
    # -blockdev (not -drive) so a drive outlives its unplug and can be plugged back in
    qemu-system-x86_64 -enable-kvm -cpu host -machine q35 -smp 4 -m 4096 \
        -drive "file=$vm/disk.qcow2,if=virtio,cache=writeback" -drive "file=$vm/seed.iso,media=cdrom,readonly=on" \
        -device qemu-xhci,id=xhci \
        -blockdev "driver=file,filename=$vm/ext4.img,node-name=f1" -blockdev driver=raw,file=f1,node-name=u1 \
        -device usb-storage,bus=xhci.0,drive=u1,id=usb1,serial=BACKUPEXT4 \
        -blockdev "driver=file,filename=$vm/exfat.img,node-name=f2" -blockdev driver=raw,file=f2,node-name=u2 \
        -device usb-storage,bus=xhci.0,drive=u2,id=usb2,serial=BACKUPEXFAT \
        -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$port-:22" -device virtio-net-pci,netdev=n0 \
        -monitor "unix:$mon,server=on,wait=off" \
        -display none -serial "file:$vm/serial.log" -pidfile "$vm/qemu.pid" -daemonize
}
monitor() { echo "$1" | socat - "UNIX-CONNECT:$mon" >/dev/null; }
unplug() { monitor "device_del usb1"; }
plug() { monitor "device_add usb-storage,bus=xhci.0,drive=u1,id=usb1,serial=BACKUPEXT4"; }
g() { ssh -q -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 \
        -i "$vm/id_ed25519" -p "$port" tester@127.0.0.1 "$@"; }
up() { for _ in $(seq 60); do g true 2>/dev/null && return 0; sleep 5; done; echo "guest didn't come up"; exit 1; }
trap 'kill "$(cat "$vm/qemu.pid" 2>/dev/null)" 2>/dev/null || true' EXIT
boot; up
(cd "$repo" && git ls-files -co --exclude-standard -z | tar --null -T - --transform 's,^,prime/,' -c) | g 'rm -rf ~/prime && tar -x -C ~'
g 'bash -s' < "$here/guest-setup.sh"
g 'sudo systemctl reboot' || true; sleep 20; up     # the setup's upgrade may bring a new kernel (exFAT is a module)
g 'cat > ~/steps.sh' < "$here/steps.sh"
step() { g "bash ~/steps.sh $1"; }
# PRIME_BACKUP_VM_DEBUG=1: stop here and leave the guest running (ssh -p $port, monitor at $mon)
[ -z "${PRIME_BACKUP_VM_DEBUG:-}" ] || { trap - EXIT; echo "guest left running"; exit 0; }
rc=0
step plugged-in || rc=1
step first-backups || rc=1
step start-slow                 # a backup running slowly in the background
unplug                          # pull the stick out mid-copy
step after-unplug || rc=1
plug
step after-replug || rc=1
step exfat || rc=1
step timer || rc=1
g 'sudo systemctl reboot' || true; sleep 20; up
step after-reboot || rc=1
g 'cat ~/results.txt' | tee "$out/results.txt"
echo "results in $out"
exit "$rc"

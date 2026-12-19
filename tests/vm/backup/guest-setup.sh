#!/usr/bin/env bash
# Inside a disposable Arch guest only: real udisks2, real USB drives (ext4 and exFAT),
# rsync and a user systemd session for the Settings › Storage & Backup proof.
set -euo pipefail
sudo pacman -Sy --noconfirm --needed archlinux-keyring >/dev/null
sudo pacman -Syu --noconfirm --needed polkit udisks2 exfatprogs e2fsprogs rsync python >/dev/null
# A person at the desktop mounts drives without a password (active session). Over ssh
# there is no active session, so this rule stands in for it, for udisks2 only.
sudo mkdir -p /etc/polkit-1/rules.d
echo 'polkit.addRule(function(a, s) { if (a.id.indexOf("org.freedesktop.udisks2.") == 0 && s.user == "tester") return polkit.Result.YES; });' |
    sudo tee /etc/polkit-1/rules.d/90-test-udisks.rules >/dev/null
sudo systemctl enable --now udisks2 >/dev/null 2>&1
sudo loginctl enable-linger tester
# The two USB drives the host plugged in, by their serial numbers.
ext=$(readlink -f /dev/disk/by-id/usb-*BACKUPEXT4*); fat=$(readlink -f /dev/disk/by-id/usb-*BACKUPEXFAT*)
sudo mkfs.ext4 -q -F -L BackupDisk "$ext"
# Like a stick from a shop: one partition, formatted exFAT. (exFAT straight on the bare disk looks
# like a partition table to the kernel and confuses udisks2; real sticks are partitioned.)
echo 'type=7' | sudo sfdisk -q "$fat" >/dev/null; sudo udevadm settle
sudo mkfs.exfat -L STICK "${fat}1" >/dev/null
# ext4 gives the root of a fresh filesystem to root; a drive bought formatted belongs to whoever plugs it in.
m=$(mktemp -d); sudo mount "$ext" "$m"; sudo chown tester: "$m"; sudo umount "$m"; rmdir "$m"
# The installed layout prime-backup.service expects: ~/.local/share/prime-linux/layer/bin/prime-backup
mkdir -p ~/.local/share ~/.config/systemd/user ~/slowbin
ln -sfn ~/prime ~/.local/share/prime-linux
cp ~/prime/layer/systemd/prime-backup.{service,timer} ~/prime/layer/systemd/prime-session.target ~/.config/systemd/user/
# rsync slowed down, used only for the unplug-mid-backup step so the unplug lands mid-copy.
printf '#!/bin/sh\nexec /usr/bin/rsync --bwlimit=4000 "$@"\n' > ~/slowbin/rsync; chmod +x ~/slowbin/rsync
# Files to back up: 1200 files of 100 kB, a folder without write permission, a symlink.
mkdir -p ~/Documents/bulk ~/Pictures ~/.cache/junk
for i in $(seq 1200); do head -c 100000 /dev/urandom > ~/Documents/bulk/f"$i".bin; done
echo "first version" > ~/Documents/notes.txt
echo "holiday" > ~/Pictures/beach.jpg
mkdir -p ~/Documents/readonly && echo keep > ~/Documents/readonly/a.txt && chmod 555 ~/Documents/readonly
ln -sfn Documents/notes.txt ~/notes-link
head -c 1000000 /dev/urandom > ~/.cache/junk/big.bin
echo "guest ready"

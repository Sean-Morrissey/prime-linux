#!/usr/bin/env bash
# Inside a disposable Arch guest only: the real systemd-timedated, timesyncd and
# polkit for the Settings › Date & Time proof, plus waybar in a headless sway to
# see whether the bar's clock follows a new time zone.
set -euo pipefail
sudo pacman -Sy --noconfirm --needed archlinux-keyring >/dev/null
sudo pacman -Syu --noconfirm --needed polkit python python-gobject gtk4 libadwaita xorg-server-xvfb xorg-xauth \
    adwaita-icon-theme ttf-dejavu sway waybar grim >/dev/null
sudo systemctl enable --now systemd-timesyncd >/dev/null 2>&1 || true
# This cloud image enables systemd-time-wait-sync, which with automatic time off waits
# for a sync that never comes, and orders sshd behind it — the guest would boot but
# never answer after the reboot. CachyOS leaves it disabled, as here.
sudo systemctl disable systemd-time-wait-sync.service >/dev/null 2>&1 || true
sudo timedatectl set-timezone UTC
sudo timedatectl set-ntp true
sudo mkdir -p /etc/polkit-1/rules.d
# The driver switches this rule between "yes" (allowed) and "no" (refused). With the
# rule removed, polkit falls back to asking for an administrator's password, and
# with no password agent in the guest that is refused too.
sudo tee /usr/local/bin/prime-test-polkit >/dev/null <<'S'
#!/bin/sh
f=/etc/polkit-1/rules.d/90-test-timedate.rules
case "$1" in
  yes|no) printf 'polkit.addRule(function(a, s) { if (a.id.indexOf("org.freedesktop.timedate1.") == 0 && s.user == "tester") return polkit.Result.%s; });\n' \
              "$(echo "$1" | tr a-z A-Z)" > "$f" ;;
  ask) rm -f "$f" ;;
esac
sleep 1.5   # polkitd rereads its rules when the folder changes
S
sudo chmod +x /usr/local/bin/prime-test-polkit
sudo /usr/local/bin/prime-test-polkit yes
echo "guest ready"

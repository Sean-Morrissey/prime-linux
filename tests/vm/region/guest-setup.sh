#!/usr/bin/env bash
# Inside a disposable Arch guest only: real pkexec, polkit and locale-gen for the
# Settings › Language & Region proof. The helper is installed root-owned, the way
# install-system.sh does it.
set -euo pipefail
sudo pacman -Sy --noconfirm --needed archlinux-keyring >/dev/null
sudo pacman -Syu --noconfirm --needed polkit python python-gobject gtk4 libadwaita xorg-server-xvfb xorg-xauth \
    adwaita-icon-theme ttf-dejavu >/dev/null
sudo install -D -m 755 -o root -g root ~/prime/layer/system/locale/prime-locale-gen /usr/local/lib/prime-linux/prime-locale-gen
sudo mkdir -p /etc/polkit-1/rules.d
# The driver switches this rule between "yes" (allowed) and "no" (refused). With the
# rule removed, polkit falls back to asking for an administrator's password, and
# with no password agent in the guest pkexec is refused too.
sudo tee /usr/local/bin/prime-test-polkit >/dev/null <<'S'
#!/bin/sh
f=/etc/polkit-1/rules.d/90-test-pkexec.rules
case "$1" in
  yes|no) printf 'polkit.addRule(function(a, s) { if (a.id == "org.freedesktop.policykit.exec" && s.user == "tester") return polkit.Result.%s; });\n' \
              "$(echo "$1" | tr a-z A-Z)" > "$f" ;;
  ask) rm -f "$f" ;;
esac
sleep 1.5   # polkitd rereads its rules when the folder changes
S
sudo chmod +x /usr/local/bin/prime-test-polkit
sudo /usr/local/bin/prime-test-polkit yes
echo "guest ready"

#!/usr/bin/env bash
# Inside a disposable Arch guest only: the real AccountsService and polkit for the
# Settings › Users & Accounts proof. "robin" is a second person who already exists;
# the password here is test-only and exists only in this guest.
set -euo pipefail
sudo pacman -Sy --noconfirm --needed archlinux-keyring >/dev/null
sudo pacman -Syu --noconfirm --needed accountsservice polkit openssl python python-gobject gtk4 libadwaita \
    xorg-server-xvfb xorg-xauth adwaita-icon-theme ttf-dejavu >/dev/null
sudo useradd -m -c "Robin Example" robin
printf 'robin:robin-old-1\n' | sudo chpasswd
sudo mkdir -p /etc/polkit-1/rules.d
# The driver switches this rule between "yes" (allowed) and "no" (refused). With the
# rule removed, polkit falls back to asking for an administrator's password, and
# with no password agent in the guest that is refused too.
sudo tee /usr/local/bin/prime-test-polkit >/dev/null <<'S'
#!/bin/sh
f=/etc/polkit-1/rules.d/90-test-accounts.rules
case "$1" in
  yes|no) printf 'polkit.addRule(function(a, s) { if (a.id.indexOf("org.freedesktop.accounts.") == 0 && s.user == "tester") return polkit.Result.%s; });\n' \
              "$(echo "$1" | tr a-z A-Z)" > "$f" ;;
  ask) rm -f "$f" ;;
esac
sleep 1.5   # polkitd rereads its rules when the folder changes
S
sudo chmod +x /usr/local/bin/prime-test-polkit
sudo /usr/local/bin/prime-test-polkit yes
sudo systemctl enable accounts-daemon >/dev/null 2>&1 || true
echo "guest ready"

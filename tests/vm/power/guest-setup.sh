#!/usr/bin/env bash
# Inside a disposable Arch guest only: a real Wayland session for the Settings ›
# Power & Battery proof — sway (headless), hypridle, hyprlock, logind, polkit,
# NetworkManager — and the lid helper installed root-owned like install-system.sh does.
set -euo pipefail
sudo pacman -Sy --noconfirm --needed archlinux-keyring >/dev/null
sudo pacman -Syu --noconfirm --needed polkit sway hypridle hyprlock mesa networkmanager python python-gobject \
    jq ttf-dejavu bc curl >/dev/null
sudo install -D -m 755 -o root -g root ~/prime/layer/system/power/prime-lid /usr/local/lib/prime-linux/prime-lid
sudo mkdir -p /etc/polkit-1/rules.d
echo 'polkit.addRule(function(a, s) { if (a.id == "org.freedesktop.policykit.exec" && s.user == "tester") return polkit.Result.YES; });' |
    sudo tee /etc/polkit-1/rules.d/90-test-pkexec.rules >/dev/null
# A person at the screen is in the seat's active session, which may sleep the computer
# without a password. The ssh login that holds the test's session is not active, so this
# rule stands in for that, for sleep only.
echo 'polkit.addRule(function(a, s) { if (a.id.indexOf("org.freedesktop.login1.suspend") == 0 && s.user == "tester") return polkit.Result.YES; });' |
    sudo tee /etc/polkit-1/rules.d/90-test-suspend.rules >/dev/null
# NetworkManager runs the network, as on Prime (the cloud image ships systemd-networkd)
sudo systemctl disable systemd-networkd.service systemd-networkd.socket >/dev/null 2>&1 || true
sudo systemctl enable NetworkManager.service >/dev/null 2>&1
sudo loginctl enable-linger tester
mkdir -p ~/.local/share ~/.config/hypr ~/ctl
ln -sfn ~/prime ~/.local/share/prime-linux
: > ~/.config/hypr/hyprland.conf          # the toolbox keeps its own block in this file
# the theme file the lock screen sources
python3 -c "import sys; sys.path.insert(0, '$HOME/prime/layer/lib'); import prime_tokens; prime_tokens.generate_all()" 2>/dev/null || true
echo "guest ready"

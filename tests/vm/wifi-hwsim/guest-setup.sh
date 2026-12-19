#!/usr/bin/env bash
# Inside a disposable Arch guest only: simulated Wi-Fi radios for the Settings proof.
# wlan0 is managed by NetworkManager (the "laptop"); wlan1 broadcasts "Prime Test Secure"
# (WPA2), wlan2 is the hidden "Prime Test Hidden"; wlan3 plays a phone joining the hotspot.
# Passwords here are test-only and exist only in this guest.
set -euo pipefail
sudo pacman -Sy --noconfirm --needed archlinux-keyring >/dev/null
sudo pacman -Syu --noconfirm --needed networkmanager hostapd dnsmasq iw wireguard-tools python python-gobject \
    gtk4 libadwaita xorg-server-xvfb xorg-xauth adwaita-icon-theme ttf-dejavu polkit >/dev/null
echo "options mac80211_hwsim radios=4" | sudo tee /etc/modprobe.d/hwsim.conf >/dev/null
echo mac80211_hwsim | sudo tee /etc/modules-load.d/hwsim.conf >/dev/null
sudo mkdir -p /etc/NetworkManager/conf.d /etc/polkit-1/rules.d /etc/prime-ap
printf '[keyfile]\nunmanaged-devices=interface-name:eth*;interface-name:en*;interface-name:wlan1;interface-name:wlan2;interface-name:wlan3\n' |
    sudo tee /etc/NetworkManager/conf.d/90-test.conf >/dev/null
printf 'polkit.addRule(function(a, s) { if (a.id.indexOf("org.freedesktop.NetworkManager.") == 0 && s.user == "%s") return polkit.Result.YES; });\n' "$USER" |
    sudo tee /etc/polkit-1/rules.d/90-test-nm.rules >/dev/null
ap() { # iface ssid passphrase channel subnet hidden
    printf 'interface=%s\ndriver=nl80211\nssid=%s\nhw_mode=g\nchannel=%s\nwpa=2\nwpa_key_mgmt=WPA-PSK\nrsn_pairwise=CCMP\nwpa_passphrase=%s\nignore_broadcast_ssid=%s\n' \
        "$1" "$2" "$4" "$3" "$6" | sudo tee "/etc/prime-ap/$1.conf" >/dev/null
    echo "$5" | sudo tee "/etc/prime-ap/$1.subnet" >/dev/null
}
ap wlan1 "Prime Test Secure" first-pass-1 1 10.91 0
ap wlan2 "Prime Test Hidden" hidden-pass-2 6 10.92 1
sudo tee /usr/local/bin/prime-ap >/dev/null <<'S'
#!/bin/bash
# prime-ap IFACE: test access point with DHCP on a simulated radio
i=$1; n=$(cat /etc/prime-ap/$i.subnet)
for _ in $(seq 50); do [ -e /sys/class/net/$i ] && break; sleep .2; done
ip addr flush dev "$i"; ip addr add "$n.0.1/24" dev "$i"; ip link set "$i" up
dnsmasq --interface="$i" --bind-interfaces --except-interface=lo --dhcp-range="$n.0.10,$n.0.50,12h" \
    --pid-file="/run/prime-dhcp-$i.pid" --conf-file=/dev/null
exec hostapd "/etc/prime-ap/$i.conf"
S
sudo chmod +x /usr/local/bin/prime-ap
sudo tee /etc/systemd/system/prime-ap@.service >/dev/null <<'U'
[Unit]
Description=Test access point on %i
After=systemd-modules-load.service
[Service]
ExecStart=/usr/local/bin/prime-ap %i
ExecStopPost=/bin/sh -c "kill $(cat /run/prime-dhcp-%i.pid) 2>/dev/null; true"
[Install]
WantedBy=multi-user.target
U
sudo systemctl daemon-reload
sudo systemctl enable NetworkManager prime-ap@wlan1 prime-ap@wlan2 >/dev/null 2>&1
echo "guest ready: reboot, then run drive.py"

#!/usr/bin/env bash
# shellcheck disable=SC2016  # guest commands are expanded in the guest
# Getting to Settings on a real Prime guest, with real keys and a real click
# sent through QEMU: Super+I and Super+Alt+Space open it (once — pressing again
# keeps the one window), Spotlight opens it on the page searched for and moves
# an open window to the next one, and the Settings icon in the dock opens it.
# Where it landed is read from Hyprland: the window's class and its title, which
# names the page. Disposable guest only.
#   PRIME_PAGES_GUEST=path/to/standard bash tests/vm/pages/reach.sh
set -uo pipefail
G="${PRIME_PAGES_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/reach-results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/reach-results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/reach-results.txt"; fails=$((fails + 1)); }
qemu() { (cd "$dir" && python3 control.py "$@"); }
gs() {
    "$G" ssh "export XDG_RUNTIME_DIR=/run/user/1000 HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t /run/user/1000/hypr | head -1); $1"; }
titles() { gs 'hyprctl -j clients | jq -r ".[] | select(.class == \"org.primelinux.Settings\") | .title"'; }
close() { gs 'pkill -f "^[^ ]*python3? [^ ]*prime-system-settings"; pkill -f "^[^ ]*python3? [^ ]*prime-spotlight"; sleep 1; true'; }
landed() { # exactly one Settings window, titled $1
    local t
    for _ in $(seq 25); do
        t="$(titles)"
        [ "$t" = "$1" ] && return 0
        sleep 1
    done
    echo "Settings windows: [$(echo "$t" | tr '\n' '|')]"; return 1; }
check() { local what=$1; shift; if "$@" >/tmp/reach-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/reach-check.out | head -6; fi; }
wake() { qemu move-640-400 move-700-420 >/dev/null; gs 'hyprctl dispatch dpms on >/dev/null 2>&1; true'; }

close; wake
check "Super+I opens Settings at Home" eval 'qemu hot-meta_l-i >/dev/null && landed Settings'
check "Super+I again: still one Settings window, not a second" eval 'qemu hot-meta_l-i wait-2 >/dev/null && landed Settings'
close; wake
check "Super+Alt+Space opens Settings too" eval 'qemu hot-meta_l-alt-spc >/dev/null && landed Settings'
close; wake
check "Spotlight: 'bluetooth', Enter opens Settings on Bluetooth" \
    eval 'qemu hot-meta_l-spc wait-2 type-bluetooth wait-2 key-ret >/dev/null && landed Bluetooth'
check "Spotlight with Settings open: 'sound' moves the same window to Sound" \
    eval 'qemu hot-meta_l-spc wait-2 type-sound wait-2 key-ret >/dev/null && landed Sound'
(cd "$dir" && python3 frame.py reach-spotlight-sound) >/dev/null 2>&1
close; wake
# the dock hides until the pointer reaches the bottom edge; Settings is its third icon of four
dock_click() {
    local x y w h
    qemu move-640-700 move-640-799 wait-1.5 >/dev/null
    read -r x y w h <<<"$(gs 'hyprctl -j layers | jq -r "[.[] | .levels[] | .[] | select(.namespace == \"nwg-dock\")][0] | \"\(.x) \(.y) \(.w) \(.h)\""')"
    [ "${w:-null}" != null ] || { echo "the dock didn't come up"; return 1; }
    (cd "$dir" && python3 frame.py reach-dock) >/dev/null 2>&1
    qemu "click-$((x + w * 5 / 8))-$((y + h / 2))" >/dev/null
}
check "the dock's Settings icon opens Settings" eval 'dock_click && landed Settings'
close
echo "$fails failed" | tee -a "$out/reach-results.txt"
[ "$fails" = 0 ]

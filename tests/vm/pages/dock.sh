#!/usr/bin/env bash
# shellcheck disable=SC2016  # guest commands are expanded in the guest
# The Dock page's choices on a real Prime guest: each one, made through the
# Settings toolbox inside the signed-in session (what the page's tiles and switch
# call), restarts the real nwg-dock-hyprland with the matching arguments — edge,
# icon size, hiding — and the dock's layer surface sits on that edge of the
# screen. Then Reset. Disposable guest only.
#   PRIME_PAGES_GUEST=path/to/standard bash tests/vm/pages/dock.sh
set -uo pipefail
G="${PRIME_PAGES_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/dock-results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/dock-results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/dock-results.txt"; fails=$((fails + 1)); }
gs() {
    "$G" ssh "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
        export WAYLAND_DISPLAY=\$(ls /run/user/1000 | grep -m1 '^wayland-[0-9]*\$') HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t /run/user/1000/hypr | head -1)
        P=~/.local/share/prime-linux/layer/bin; $1"; }
inside() {
    gs "rm -f /tmp/in.rc; \$P/prime-hypr dispatch exec \"bash -c '$1 >/tmp/in.out 2>&1; echo \\\$? >/tmp/in.rc'\" >/dev/null
        for i in \$(seq 150); do [ -s /tmp/in.rc ] && break; sleep .2; done; cat /tmp/in.out; [ \"\$(cat /tmp/in.rc)\" = 0 ]"; }
setting() {
    printf '%s/prime-settings run change_setting %q | jq -e .ok >/dev/null\n' "\$HOME/.local/share/prime-linux/layer/bin" \
        "{\"setting\":\"$1\",\"value\":\"$2\"}" | "$G" ssh 'cat > /tmp/tool.sh'
    inside "bash /tmp/tool.sh"; }
dock_args() { gs 'pgrep -a nwg-dock-hyprl | head -1'; }
args_have() { # wait for the restarted dock, then every word given is in its arguments
    local a
    for _ in $(seq 20); do
        a=" $(dock_args) "
        local ok=1 w
        for w in "$@"; do case "$w" in !*) [[ "$a" == *" ${w#!} "* ]] && ok=0 ;; *) [[ "$a" == *" $w "* ]] || ok=0 ;; esac; done
        [ $ok = 1 ] && return 0
        sleep 1
    done
    echo "dock: $a"; return 1; }
edge() { # where the dock is: its layer surface, or while hidden the hotspot that brings it back (x y w h)
    gs "hyprctl -j layers | jq -r '[.[] | .levels[] | .[] | select(.namespace | test(\"nwg-dock|hotspot\"))][0] | \"\\(.x) \\(.y) \\(.w) \\(.h)\"'"; }
on_edge() {
    local e=$1 x y w h
    for _ in $(seq 10); do
        read -r x y w h <<<"$(edge)"
        case "$e" in
            bottom) [ "${y:-0}" -gt 600 ] && [ "${w:-0}" -gt "${h:-0}" ] && return 0 ;;
            left)   [ "${x:-999}" -lt 50 ] && [ "${h:-0}" -gt "${w:-0}" ] && return 0 ;;
            right)  [ "${x:-0}" -gt 1100 ] && [ "${h:-0}" -gt "${w:-0}" ] && return 0 ;;
        esac
        sleep 1
    done
    echo "dock surface: $x $y $w $h"; return 1; }
check() { local what=$1; shift; if "$@" >/tmp/dock-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/dock-check.out | head -8; fi; }

check "as shipped: the dock runs at the bottom, medium icons, hiding until needed" \
    eval 'args_have -p bottom -i 44 -d && on_edge bottom'
check "Position Left: the dock restarts on the left edge" eval 'setting dock_position left && args_have -p left && on_edge left'
check "Position Right: on the right edge" eval 'setting dock_position right && args_have -p right && on_edge right'
check "Size Large: bigger icons (-i 56)" eval 'setting dock_size large && args_have -i 56 -p right'
check "Hide switch off: always showing (-x, no -d)" eval 'setting dock_mode always && args_have -x !-d'
printf '%s/prime-settings run reset_settings %q | jq -e .ok >/dev/null\n' "\$HOME/.local/share/prime-linux/layer/bin" \
    '{"section":"dock"}' | "$G" ssh 'cat > /tmp/tool.sh'
check "Reset: bottom, medium, hiding again" eval 'inside "bash /tmp/tool.sh" && args_have -p bottom -i 44 -d && on_edge bottom'
echo "$fails failed" | tee -a "$out/dock-results.txt"
[ "$fails" = 0 ]

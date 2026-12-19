#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2329,SC2034  # guest commands are expanded in the guest; helpers run through check; values used inside eval strings
# Settings › Top Bar on real Hyprland 0.57 with the real waybar, each change read
# back from the screen: the clock's text measured in frames of the guest's display
# (wider with seconds, narrower without the date, changing second to second), the
# items on the right measured the same way (the drawn part of the bar shrinks when
# they're hidden and grows back), and the bar's own config. Changes reload the
# running bar without restarting it. The bar stays reachable: Restart, Super+W and
# a stopped bar brought back; the keyboard list (Super+Alt+B) follows the items.
# Then sign out and in: the choices hold. Changes go through the Settings toolbox
# inside the signed-in session. Disposable Prime guest only (signed in on seat 0,
# the working tree's layer/ copied in), its fixture password.
#   PRIME_BAR_GUEST=path/to/standard bash tests/vm/bar/hyprland.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
G="${PRIME_BAR_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/bar-results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/bar-results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/bar-results.txt"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/tmp/bar-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/bar-check.out | head -12; fi; }
qemu() { (cd "$dir" && python3 control.py "$@"); }
gs() { # a command in the guest with the signed-in session's environment
    "$G" ssh "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
        export WAYLAND_DISPLAY=\$(ls /run/user/1000 | grep -m1 '^wayland-[0-9]*\$') HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t /run/user/1000/hypr | head -1)
        P=~/.local/share/prime-linux/layer/bin; $1"; }
inside() { # run inside Hyprland, i.e. in the signed-in session, the way Settings does
    gs "rm -f /tmp/in.rc; \$P/prime-hypr dispatch exec \"bash -c '$1 >/tmp/in.out 2>&1; echo \\\$? >/tmp/in.rc'\" >/dev/null
        for i in \$(seq 150); do [ -s /tmp/in.rc ] && break; sleep .2; done; cat /tmp/in.out; [ \"\$(cat /tmp/in.rc)\" = 0 ]"; }
tool() { # a Settings toolbox call, inside the session
    printf 'PRIME_CONFIRM_ANSWER=yes %s/prime-settings run %s %q | tee /tmp/tool.json | jq -e .ok >/dev/null\n' \
        "\$HOME/.local/share/prime-linux/layer/bin" "$1" "$2" | "$G" ssh 'cat > /tmp/tool.sh'
    inside "bash /tmp/tool.sh"; }
refused() { ! tool "$@" && gs 'jq -e ".status == \"invalid\"" /tmp/tool.json' >/dev/null; }
setting() { tool change_setting "{\"setting\":\"$1\",\"value\":\"$2\"}"; }
item() { tool set_bar_item "{\"item\":\"$1\",\"shown\":\"$2\"}"; }
wait_for() { local s=$1; shift; for _ in $(seq "$s"); do "$@" 2>/dev/null && return 0; sleep 1; done; return 1; }
frame() { (cd "$dir" && python3 frame.py "$1") >/dev/null; }
# the screen is 1280 wide; the bar is the top 34 px; the clock sits in the middle
W=$(gs 'hyprctl -j monitors | jq ".[0].width"'); MID=$((W / 2))
clock_ink() { frame clock; python3 "$here/ink.py" "$out/clock.png" $((MID - 200)) 4 $((MID + 200)) 30; }
clock_width() { local l r; read -r l r <<<"$(clock_ink)"; echo $((r - l)); }
right_ink() { # where the right-hand items begin
    frame right; local l r; read -r l r <<<"$(python3 "$here/ink.py" "$out/right.png" $((MID + 220)) 4 "$W" 30)"; : "$r"; echo "$l"; }
# the status icons in their group; the guest has no battery, so waybar draws none for it
bar_json() { gs "jq -c $(printf %q "$1") /run/user/1000/prime-bar/top.json"; }
status_left() { bar_json '."group/status".modules // [] | map(select(. != "battery"))'; }
fmt_is() { [ "$(gs 'jq -r .clock.format /run/user/1000/prime-bar/top.json')" = "$1" ]; }
bar_pid() { gs 'pgrep -xo waybar'; }
bar_up() { gs 'pgrep -x waybar >/dev/null && hyprctl -j layers | jq -e "[.. | objects | select(.namespace? == \"waybar\" and .y == 0)] | length > 0" >/dev/null'; }
keys_has() { gs "\$P/prime-bar --keys --list | cut -f1 | grep -qx '$1'"; }
moved_right() { [ "$(right_ink)" -gt "$1" ]; }
same_place() { local now; now=$(right_ink); [ "$now" -ge $(($1 - 3)) ] && [ "$now" -le $(($1 + 3)) ]; }
widths() { local w; w=$(clock_width); test "$w" "$1" "$2"; }   # widths -gt N, widths -lt N
ticks() { frame tick-a; sleep 1.2; frame tick-b
    python3 -c 'import sys; from PIL import Image, ImageChops; a, b = (Image.open(p).crop((int(sys.argv[3]) - 200, 4, int(sys.argv[3]) + 200, 30)) for p in sys.argv[1:3]); sys.exit(0 if ImageChops.difference(a.convert("RGB"), b.convert("RGB")).getbbox() else 1)' \
        "$out/tick-a.png" "$out/tick-b.png" "$MID"; }
signed_in() { gs 'loginctl list-sessions --no-legend | awk "\$4 == \"seat0\" && \$3 != \"sddm\"" | grep -q . && hyprctl -j layers | grep -q waybar'; }

gs 'pkill -f "[p]rime-welcome"; true' >/dev/null
# the guest may have sat idle long enough to turn its screen off: wake it, as a person would
qemu move-640-400 wait-1 move-700-450 wait-1 >/dev/null
gs '$P/prime-hypr dispatch dpms on >/dev/null 2>&1; true'; sleep 2
tool reset_settings '{"section":"bar"}' >/dev/null; setting clock_24h off >/dev/null
sleep 3
check "To begin: the bar is up, its clock as shipped" fmt_is '{:%a %b %e   %I:%M %p}'
w0=$(clock_width); r0=$(right_ink); pid0=$(bar_pid)
check "…the clock text is ${w0} px wide, the right-hand items start at x=${r0}" test "$w0" -gt 60 -a "$r0" -gt "$MID"
(cd "$dir" && ./standard frame bar-shipped) >/dev/null

# ── clock ─────────────────────────────────────────────────────────────
check "Show seconds on" setting clock_seconds on
check "…the running bar is given %S" wait_for 8 fmt_is '{:%a %b %e   %I:%M:%S %p}'
check "…and the clock on screen gets wider (${w0} px → more)" wait_for 8 widths -gt $((w0 + 8))
check "…and changes second to second" ticks
check "…the bar was reloaded, not restarted (waybar ${pid0} still)" test "$(bar_pid)" = "$pid0"
(cd "$dir" && ./standard frame bar-seconds) >/dev/null
check "Show the date off, Show the weekday off" eval 'setting clock_date off && setting clock_weekday off'
check "…the bar is given the time alone" wait_for 8 fmt_is '{:%I:%M:%S %p}'
check "…and the clock on screen narrows to well under its shipped width" wait_for 8 widths -lt $((w0 * 3 / 4))
check "24-hour time on" setting clock_24h on
check "…%H, no AM/PM" wait_for 8 fmt_is '{:%H:%M:%S}'
w24=$(clock_width)
check "…narrower still on screen, with no AM/PM (${w24} px)" test "$w24" -lt $((w0 / 2))
(cd "$dir" && ./standard frame bar-24h-time-only) >/dev/null
check "Weekday and date back, seconds off, 12-hour" eval 'setting clock_date on && setting clock_weekday on && setting clock_seconds off && setting clock_24h off'
check "…the clock is the shipped one again, on screen too (${w0} px)" wait_for 8 widths -le $((w0 + 3))

# ── items ─────────────────────────────────────────────────────────────
check "Hide the network, Bluetooth and sound icons" eval 'item network off && item bluetooth off && item audio off'
check "…gone from the running bar's config" wait_for 8 eval '[ "$(status_left)" = "[]" ]'
check "…the right-hand items start further right on screen (x=${r0} → more)" wait_for 8 moved_right $((r0 + 30))
r1=$(right_ink)
(cd "$dir" && ./standard frame bar-items-hidden) >/dev/null
check "…and out of the keyboard list (Super+Alt+B)" eval '! keys_has bar.network && ! keys_has bar.audio'
check "Show the usage meters" item stats on
check "…on the bar, where the status icons were" wait_for 8 eval 'bar_json ".\"modules-right\"" | grep -q "\"group/status\",\"group/stats\""'
check "…the right-hand items start further left again (x=${r1} → less)" wait_for 8 eval '[ "$(right_ink)" -lt $((r1 - 30)) ]'
check "…and Processor is in the keyboard list" keys_has bar.cpu
(cd "$dir" && ./standard frame bar-stats) >/dev/null
check "Power can't be hidden (refused, nothing changed)" refused set_bar_item '{"item":"power","shown":"off"}'
check "Quick Settings can't be hidden either" refused set_bar_item '{"item":"toggles","shown":"off"}'

# ── reachable ─────────────────────────────────────────────────────────
check "Restart the bar (the page's button runs prime-bar restart)" inside "\$P/prime-bar restart"
check "…a new bar, up and drawn" wait_for 15 eval 'bar_up && [ "$(bar_pid)" != "$pid0" ]'
check "…with the choices still on it (meters, no status icons)" wait_for 8 eval 'bar_json ".\"modules-right\"" | grep -q group/stats && [ "$(status_left)" = "[]" ]'
pid1=$(bar_pid)
qemu hot-meta_l-w wait-3 >/dev/null
check "Super+W restarts it too" wait_for 15 eval 'bar_up && [ "$(bar_pid)" != "$pid1" ]'
gs 'systemctl --user stop prime-bar@top.service' >/dev/null
check "With the bar stopped (as when it's crashed), there is no bar" eval '! bar_up'
check "…Start the bar brings it back" eval 'inside "\$P/prime-bar restart" && wait_for 15 bar_up'

# ── persistence ───────────────────────────────────────────────────────
setting clock_seconds on >/dev/null
gs '$P/prime-hypr dispatch exit >/dev/null 2>&1; true'
sleep 8; qemu unlock wait-15 >/dev/null
check "Signed out and in again" wait_for 40 signed_in
sleep 5
check "…the clock still has seconds" wait_for 10 fmt_is '{:%a %b %e   %I:%M:%S %p}'
check "…the status icons are still hidden and the meters shown" eval 'bar_json ".\"modules-right\"" | grep -q group/stats && [ "$(status_left)" = "[]" ]'
check "…and the clock on screen ticks each second" ticks
(cd "$dir" && ./standard frame bar-after-signin) >/dev/null

# ── reset ─────────────────────────────────────────────────────────────
check "Reset (Top Bar)" tool reset_settings '{"section":"bar"}'
check "…the clock as shipped" wait_for 8 fmt_is '{:%a %b %e   %I:%M %p}'
check "…and the items: status icons back, meters gone" wait_for 8 eval '[ "$(status_left)" = "[\"network\",\"bluetooth\",\"custom/audio\"]" ] && ! bar_json ".\"modules-right\"" | grep -q group/stats'
check "…on screen exactly where they started (x=${r0})" wait_for 8 same_place "$r0"
check "…and the clock as wide as it was (${w0} px)" wait_for 8 widths -le $((w0 + 3))
echo "results in $out/bar-results.txt"
exit $((fails > 0))

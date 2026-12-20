#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2329  # guest commands are expanded in the guest; helpers run through check
# Accessibility settings on real Hyprland 0.57, each read back where the desktop
# uses it: the pointer measured on screen (two frames of the guest's display, the
# pointer there and moved away), text size from the GTK font setting and the bar's
# real height, high contrast from Hyprland's window border, reduce motion from
# Hyprland's animation and blur options, zoom pressed on the guest's keyboard
# through QEMU, the screen reader as a running Orca with speech started. Then a
# sign-out and sign-in: the pointer size holds at login. Changes go through the
# Settings toolbox inside the signed-in session. Disposable Prime guest only
# (signed in on seat 0, the working tree's layer/ copied in), its fixture password.
#   PRIME_A11Y_GUEST=path/to/standard bash tests/vm/accessibility/hyprland.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
G="${PRIME_A11Y_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/a11y-results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/a11y-results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/a11y-results.txt"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/tmp/a11y-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/a11y-check.out | head -12; fi; }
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
setting() { tool change_setting "{\"setting\":\"$1\",\"value\":$2}"; }
option() { # (jq's // would skip a false, so pick the field by name)
    gs "hyprctl -j getoption $1 | jq -r 'if has(\"bool\") then .bool elif has(\"int\") then .int elif has(\"float\") then .float elif has(\"gradient\") then .gradient else .str end'"; }
option_is() { [ "$(option "$1")" = "$2" ]; }
wait_for() { local s=$1; shift; for _ in $(seq "$s"); do "$@" 2>/dev/null && return 0; sleep 1; done; return 1; }
pointer() { # the pointer's size on screen, over the desktop: "W H"
    qemu move-700-500 wait-1 >/dev/null; (cd "$dir" && python3 frame.py ptr-a)
    qemu move-200-300 wait-1 >/dev/null; (cd "$dir" && python3 frame.py ptr-b)
    python3 "$here/cursor-size.py" "$out/ptr-a.png" "$out/ptr-b.png" 700 500; }
pointer_height() { local w h; read -r w h <<<"$(pointer)"; : "$w"; echo "${h:-0}"; }
clock_height() { # the bar's clock text, measured in a frame of the screen (the bar itself keeps its height)
    (cd "$dir" && python3 frame.py bar-now) && python3 "$here/text-height.py" "$out/bar-now.png" 500 0 780 34; }
child_env_has() { gs "\$P/prime-hypr dispatch exec 'env > /tmp/child-env.txt' >/dev/null; sleep 1; grep -qx '$1' /tmp/child-env.txt"; }
font() { gs 'gsettings get org.gnome.desktop.interface font-name'; }
orca_on() { gs 'pgrep -x orca >/dev/null && [ "$(gsettings get org.gnome.desktop.a11y.applications screen-reader-enabled)" = true ]'; }
orca_off() { gs '! pgrep -x orca >/dev/null && [ "$(gsettings get org.gnome.desktop.a11y.applications screen-reader-enabled)" = false ]'; }
speaking() { gs 'pgrep -f "[s]peech-dispatcher" >/dev/null'; }
cursor_setting_is() { [ "$(gs 'gsettings get org.gnome.desktop.interface cursor-size')" = "$1" ]; }
text_back() { [ "$(font)" = "$font0" ] && [ "$(clock_height)" = "$bar0" ]; }
border_back() { option_is general:col.active_border "$border0" && option_is general:border_size "$size0"; }
motion_back() { option_is animations:enabled true && option_is decoration:blur:enabled true; }
reset_back() { option_is animations:enabled true && option_is cursor:zoom_factor 1.000000; }
signed_in() { gs 'loginctl list-sessions --no-legend | awk "\$4 == \"seat0\" && \$3 != \"sddm\"" | grep -q . && hyprctl -j layers | grep -q waybar'; }

gs 'pkill -f "[p]rime-welcome"; true' >/dev/null
tool reset_settings '{"section":"accessibility"}' >/dev/null
h24=$(pointer_height); bar0=$(clock_height); font0=$(font)
check "To begin: pointer ${h24} px tall on screen, the bar's clock text ${bar0} px, font ${font0}" test "$h24" -ge 10 -a "$h24" -le 24

# ── pointer size ──────────────────────────────────────────────────────
check "Pointer size › Extra large (40), through the toolbox" setting cursor_size 40
h40=$(pointer_height)
check "…the pointer on screen grows at once (${h24} → ${h40} px tall)" test "$h40" -ge $((h24 * 3 / 2))
check "…GTK apps are told (cursor-size 40)" cursor_setting_is 40
check "…and apps opened from now on get XCURSOR_SIZE=40" child_env_has XCURSOR_SIZE=40
(cd "$dir" && ./standard frame a11y-pointer-40)

# ── text size ─────────────────────────────────────────────────────────
check "Text size › Larger (as the page does it: prime-theme in the session)" inside "\$P/prime-theme --set-text larger"
sleep 3; bar1=$(clock_height); font1=$(font)
check "…GTK apps get the bigger font (${font0} → ${font1})" test "$font1" != "$font0"
check "…the bar's clock text grows with it (${bar0} → ${bar1} px tall)" test "$bar1" -gt "$bar0"
(cd "$dir" && ./standard frame a11y-text-larger)
check "Text size › Default" inside "\$P/prime-theme --set-text default"
check "…font and the bar's text back (${font0}, ${bar0} px)" wait_for 8 text_back

# ── high contrast ─────────────────────────────────────────────────────
border0=$(option general:col.active_border); size0=$(option general:border_size)
check "High contrast on" setting appearance_mode '"high-contrast"'
sleep 3; border1=$(option general:col.active_border); size1=$(option general:border_size)
check "…Hyprland: the focused window's border is solid (${border0} → ${border1})" test "${border1:0:2}" = ff
check "…and thicker (${size0} → ${size1} px)" test "$size1" -gt "$size0"
(cd "$dir" && ./standard frame a11y-high-contrast)
check "High contrast off" setting appearance_mode '"dark"'
check "…border back to ${border0}, ${size0} px" wait_for 8 border_back

# ── reduce motion ─────────────────────────────────────────────────────
check "Reduce motion on" setting reduce_motion '"on"'
check "…Hyprland: animations off" wait_for 8 option_is animations:enabled false
check "…Hyprland: blur off" wait_for 8 option_is decoration:blur:enabled false
check "Reduce motion off" setting reduce_motion '"off"'
check "…animations and blur back" wait_for 8 motion_back

# ── zoom, on the keyboard ─────────────────────────────────────────────
qemu hot-meta_l-alt-equal wait-1 >/dev/null
check "Super+Alt+= zooms the screen to 150%" option_is cursor:zoom_factor 1.500000
qemu hot-meta_l-alt-equal wait-1 >/dev/null
check "…again: 200%" option_is cursor:zoom_factor 2.000000
(cd "$dir" && ./standard frame a11y-zoom)
qemu hot-meta_l-alt-minus wait-1 >/dev/null
check "Super+Alt+- zooms out to 150%" option_is cursor:zoom_factor 1.500000
qemu hot-meta_l-alt-0 wait-1 >/dev/null
check "Super+Alt+0 back to 100%" option_is cursor:zoom_factor 1.000000

# ── screen reader ─────────────────────────────────────────────────────
check "Screen reader on, through the toolbox" setting screen_reader '"on"'
check "…Orca is running and apps are told" wait_for 10 orca_on
check "…and speaking: speech-dispatcher started for it" wait_for 15 speaking
qemu hot-meta_l-alt-esc wait-3 >/dev/null
check "Super+Alt+Escape turns it off: Orca gone, apps told" wait_for 10 orca_off
qemu hot-meta_l-alt-esc wait-3 >/dev/null
check "…and on again" wait_for 10 orca_on
check "Screen reader off" setting screen_reader '"off"'
check "…Orca gone" wait_for 10 orca_off

# ── reset leaves the screen reader alone ──────────────────────────────
setting reduce_motion '"on"' >/dev/null; setting screen_reader '"on"' >/dev/null
qemu hot-meta_l-alt-equal wait-1 >/dev/null
check "Reset (Accessibility)" tool reset_settings '{"section":"accessibility"}'
check "…motion back and zoom back to 100%" wait_for 8 reset_back
hr=$(pointer_height)
check "…the pointer is back to ${h24} px (now ${hr})" test "$hr" -le $((h24 + 2))
check "…and the screen reader is still on" orca_on
setting screen_reader '"off"' >/dev/null

# ── the pointer size holds at sign-in ─────────────────────────────────
setting cursor_size 40 >/dev/null
gs '$P/prime-hypr dispatch exit >/dev/null 2>&1; true'
sleep 8; qemu unlock wait-15 >/dev/null
check "Signed out and in again" wait_for 40 signed_in
sleep 6
check "…the session starts with XCURSOR_SIZE=40 for its apps" child_env_has XCURSOR_SIZE=40
hl=$(pointer_height)
check "…and the pointer on screen is the large one at login (${hl} px tall)" test "$hl" -ge $((h24 * 3 / 2))
setting cursor_size 24 >/dev/null
echo "results in $out/a11y-results.txt"
exit $((fails > 0))

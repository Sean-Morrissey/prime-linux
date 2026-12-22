#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2329,SC2034  # guest commands are expanded in the guest; helpers run through check; values used inside eval strings
# Mouse & Touchpad and Appearance on real Hyprland 0.57, each change read back
# where the desktop uses it: Hyprland's live input options (acceleration,
# left-handed, speed, each scrolling direction, the touchpad while typing, tap);
# the mode and wallpaper measured in frames of the guest's screen; the accent in
# Hyprland's window border; layout, style, fine-tune and effects in Hyprland's
# options and in real windows (side by side or floating); and a rule for one
# app, chosen the way the page chooses it, applied to a real terminal window.
# Then Reset. Changes go through the Settings toolbox and prime-theme inside the
# signed-in session. Disposable Prime guest only, its fixture password.
#   PRIME_PAGES_GUEST=path/to/standard bash tests/vm/pages/hyprland.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
G="${PRIME_PAGES_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/pages-results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/pages-results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/pages-results.txt"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/tmp/pages-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/pages-check.out | head -12; fi; }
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
setting() { tool change_setting "{\"setting\":\"$1\",\"value\":\"$2\"}"; }
option() { # (jq's // would skip a false, so pick the field by name)
    gs "hyprctl -j getoption $1 | jq -r 'if has(\"bool\") then (if .bool then 1 else 0 end) elif has(\"css\") then .css elif has(\"int\") then .int elif has(\"float\") then .float elif has(\"custom\") then .custom elif has(\"gradient\") then .gradient else .str end'"; }
option_is() { [ "$(option "$1")" = "$2" ]; }
option_has() { grep -q "$2" < <(option "$1"); }
wait_for() { local s=$1; shift; for _ in $(seq "$s"); do "$@" 2>/dev/null && return 0; sleep 1; done; return 1; }
frame() { (cd "$dir" && python3 frame.py "$1") >/dev/null; }
colour() { frame "$1"; python3 "$here/colour.py" "$out/$1.png" "$2" "$3" "$4" "$5"; }
bright() { local r g b l; read -r r g b l <<<"$(colour "$@")"; : "$r$g$b"; echo "$l"; }
clients() { gs 'hyprctl -j clients'; }
client() { gs "hyprctl -j clients | jq -c '[.[] | select(.class == \"$1\")] | last'"; }
closeall() { gs "hyprctl -j clients | jq -r '.[] | select(.class == \"$1\") | .address' | while read -r a; do \$P/prime-hypr dispatch closewindow address:\$a >/dev/null; done; true"; }
open_app() { gs "\$P/prime-hypr dispatch exec '$1' >/dev/null"; }
count_is() { [ "$(gs "hyprctl -j clients | jq '[.[] | select(.class == \"$1\")] | length'")" = "$2" ]; }

# a clean desktop to measure
gs 'pkill -f "[p]rime-welcome"; true' >/dev/null
qemu move-640-400 wait-1 move-700-450 wait-1 >/dev/null
gs '$P/prime-hypr dispatch dpms on >/dev/null 2>&1; true'; sleep 1
tool reset_settings '{"section":"mouse"}' >/dev/null; tool reset_settings '{"section":"appearance"}' >/dev/null
closeall kitty; sleep 2
W=$(gs 'hyprctl -j monitors | jq ".[0].width"'); H=$(gs 'hyprctl -j monitors | jq ".[0].height"')

# ── Mouse & Touchpad ──────────────────────────────────────────────────
check "To begin: no acceleration, right-handed, speed 0, usual wheel, natural touchpad, tap on, touchpad paused while typing" \
    eval 'option_is input:accel_profile flat && option_is input:left_handed 0 && option_is input:sensitivity 0.000000 && option_is input:natural_scroll 0 && option_is input:touchpad:natural_scroll 1 && option_is input:touchpad:tap-to-click 1 && option_is input:touchpad:disable_while_typing 1'
check "Acceleration on → Hyprland's accel_profile is adaptive" eval 'setting mouse_acceleration on && wait_for 8 option_is input:accel_profile adaptive'
check "Left-handed on → left_handed 1" eval 'setting left_handed on && wait_for 8 option_is input:left_handed 1'
check "Pointer speed +0.50 → sensitivity 0.5" eval 'setting mouse_speed 0.5 && wait_for 8 option_is input:sensitivity 0.500000'
check "Natural scrolling (the wheel) on → natural_scroll 1, the touchpad's unchanged" eval 'setting mouse_natural_scroll on && wait_for 8 option_is input:natural_scroll 1 && option_is input:touchpad:natural_scroll 1'
check "Natural touchpad scrolling off → touchpad natural_scroll 0, the wheel's stays 1" eval 'setting natural_scroll off && wait_for 8 option_is input:touchpad:natural_scroll 0 && option_is input:natural_scroll 1'
check "Tap to click off → tap-to-click 0" eval 'setting tap_to_click off && wait_for 8 option_is input:touchpad:tap-to-click 0'
check "Touchpad works while typing on → disable_while_typing 0" eval 'setting touchpad_while_typing on && wait_for 8 option_is input:touchpad:disable_while_typing 0'
check "Reset (Mouse & Touchpad): every one back as shipped" eval 'tool reset_settings "{\"section\":\"mouse\"}" && wait_for 8 eval "option_is input:accel_profile flat && option_is input:left_handed 0 && option_is input:sensitivity 0.000000 && option_is input:natural_scroll 0 && option_is input:touchpad:natural_scroll 1 && option_is input:touchpad:tap-to-click 1 && option_is input:touchpad:disable_while_typing 1"'

# ── Appearance: mode, accent, wallpaper ───────────────────────────────
bar0=$(bright bar-dark 300 2 980 30); wall0=$(colour wall-tide 200 300 1080 700)
(cd "$dir" && ./standard frame look-shipped) >/dev/null
check "Light (as the page does it): the theme is light" eval 'setting appearance_mode light && wait_for 10 eval "gs \"jq -r .mode ~/.config/prime/theme/resolved.json\" | grep -qx light"'
check "…and the bar on screen turns light (brightness ${bar0} → much more)" wait_for 15 eval '[ "$(bright bar-light 300 2 980 30)" -gt $((bar0 + 80)) ]'
(cd "$dir" && ./standard frame look-light) >/dev/null
check "Dark again: the bar on screen back to dark" eval 'setting appearance_mode dark && wait_for 15 eval "[ \"\$(bright bar-dark2 300 2 980 30)\" -le $((bar0 + 12)) ]"'
check "Accent Emerald (prime-theme, as the page does it): Hyprland's focused border is 34d399" eval 'inside "\$P/prime-theme --studio-apply \$HOME/.local/share/prime-linux/layer/wallpapers/prime-tide.jpg 34d399 default" && wait_for 10 option_has general:col.active_border 34d399'
check "Wallpaper Ember: the screen behind the windows changes colour (${wall0})" eval 'inside "\$P/prime-theme --studio-apply \$HOME/.local/share/prime-linux/layer/wallpapers/prime-ember.jpg 34d399 default" && wait_for 15 eval "w=\$(colour wall-ember 200 300 1080 700); read -r r g b l <<<\"\$w\"; read -r r0 g0 b0 l0 <<<\"$wall0\"; [ \$r -gt \$((r0 + 25)) ] && [ \$b -lt \$b0 ]"'
(cd "$dir" && ./standard frame look-ember) >/dev/null
check "Undo (prime-theme --studio-restore) puts back the step before: Emerald stays" eval 'inside "\$P/prime-theme --studio-restore" && wait_for 10 option_has general:col.active_border 34d399'
check "…and the wallpaper is Tide again on screen" wait_for 15 eval 'w=$(colour wall-back 200 300 1080 700); read -r r g b l <<<"$w"; read -r r0 g0 b0 l0 <<<"$wall0"; [ $r -le $((r0 + 10)) ] && [ $b -ge $((b0 - 10)) ]'

# ── windows ───────────────────────────────────────────────────────────
open_app kitty; open_app kitty
check "Free (shipped): two terminals open floating" wait_for 15 eval 'count_is kitty 2 && [ "$(gs "hyprctl -j clients | jq \"[.[] | select(.class == \\\"kitty\\\") | .floating] | all\"")" = true ]'
(cd "$dir" && ./standard frame look-free) >/dev/null
closeall kitty; sleep 1
check "Side by side (window_layout tidy)" setting window_layout tidy
open_app kitty; sleep 2; open_app kitty
check "…two new terminals sit side by side, not floating, sharing the screen" wait_for 15 eval 'count_is kitty 2 && [ "$(gs "hyprctl -j clients | jq \"[.[] | select(.class == \\\"kitty\\\") | .floating] | any\"")" = false ] && [ "$(gs "hyprctl -j clients | jq \"[.[] | select(.class == \\\"kitty\\\") | .at[0]] | unique | length\"")" = 2 ]'
(cd "$dir" && ./standard frame look-tidy) >/dev/null
closeall kitty; setting window_layout free >/dev/null
check "Window style Compact: gaps 3 and corners 10 in Hyprland" eval 'tool set_look "{\"preset\":\"compact\"}" && wait_for 8 eval "option_has general:gaps_in \"^3 \" && option_is decoration:rounding 10"'
check "Fine-tune corner rounding 6 → decoration:rounding 6" eval 'setting rounding 6 && wait_for 8 option_is decoration:rounding 6'
check "Fine-tune border 3 → border_size 3" eval 'setting border_size 3 && wait_for 8 option_is general:border_size 3'
check "Frosted blur off → blur enabled 0" eval 'setting blur off && wait_for 8 option_is decoration:blur:enabled 0'
check "Animations off → animations enabled 0" eval 'setting animations off && wait_for 8 option_is animations:enabled 0'
check "Focus follows mouse on → follow_mouse 1" eval 'setting focus_follows_mouse on && wait_for 8 option_is input:follow_mouse 1'
check "…and off → follow_mouse 0" eval 'setting focus_follows_mouse off && wait_for 8 option_is input:follow_mouse 0'

# ── a rule for one app ────────────────────────────────────────────────
cls=$(gs 'python3 -c "
import gi; gi.require_version(\"Gio\", \"2.0\"); from gi.repository import Gio
a = Gio.DesktopAppInfo.new(\"kitty.desktop\")
print(a.get_startup_wm_class() or a.get_id()[:-8])"')
check "The page would match the terminal (kitty) by '${cls}'" test -n "$cls"
check "A rule for the terminal: floating, in the middle, workspace 3, 85%" tool add_window_rule "{\"match_class\":\"$cls\",\"mode\":\"float\",\"center\":true,\"workspace\":\"3\",\"opacity\":\"0.85\"}"
setting window_layout tidy >/dev/null    # so floating is the rule's doing, not the layout's
open_app kitty
check "…a real terminal window opens (class ${cls})" wait_for 20 count_is "$cls" 1
c=$(client "$cls")
check "…floating although the layout is side by side" eval '[ "$(jq -r .floating <<<"$c")" = true ]'
check "…on workspace 3" eval '[ "$(jq -r .workspace.id <<<"$c")" = 3 ]'
check "…in the middle of the screen" eval 'x=$(jq ".at[0]" <<<"$c"); w=$(jq ".size[0]" <<<"$c"); y=$(jq ".at[1]" <<<"$c"); h=$(jq ".size[1]" <<<"$c"); [ $(( (x + w / 2) - W / 2 )) -ge -12 ] && [ $(( (x + w / 2) - W / 2 )) -le 12 ] && [ $(( (y + h / 2) - H / 2 )) -ge -40 ] && [ $(( (y + h / 2) - H / 2 )) -le 40 ]'
check "…85% opaque (Hyprland's opacity for it)" eval 'gs "hyprctl getprop address:$(jq -r .address <<<"$c") opacity" | grep -q "^0.85"'
gs '$P/prime-hypr dispatch workspace 3 >/dev/null'; sleep 1.5
(cd "$dir" && ./standard frame look-rule) >/dev/null
gs '$P/prime-hypr dispatch workspace 1 >/dev/null'
closeall "$cls"; sleep 1
check "Remove the rule" tool remove_window_rule "{\"match_class\":\"$cls\"}"
open_app kitty
check "…a new terminal opens tiled, on the current workspace" wait_for 20 eval 'count_is "$cls" 1 && c=$(client "$cls") && [ "$(jq -r .floating <<<"$c")" = false ] && [ "$(jq -r .workspace.id <<<"$c")" = 1 ]'
closeall "$cls"

# ── reset ─────────────────────────────────────────────────────────────
inside "\$P/prime-theme --studio-apply \$HOME/.local/share/prime-linux/layer/wallpapers/prime-aurora.jpg c084fc default" >/dev/null
check "Reset (Appearance)" tool reset_settings '{"section":"appearance"}'
check "…the accent is Sapphire again (border 60a5fa)" wait_for 10 option_has general:col.active_border 60a5fa
check "…the wallpaper is Tide again on screen" wait_for 15 eval 'w=$(colour wall-reset 200 300 1080 700); read -r r g b l <<<"$w"; read -r r0 g0 b0 l0 <<<"$wall0"; [ ${r#-} -le $((r0 + 10)) ] && [ $b -ge $((b0 - 10)) ]'
check "…windows: free, standard style, blur and animations on" wait_for 10 eval 'option_is decoration:blur:enabled 1 && option_is animations:enabled 1 && option_is decoration:rounding 14'
echo "results in $out/pages-results.txt"
exit $((fails > 0))

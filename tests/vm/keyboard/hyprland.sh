#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2329  # guest commands are expanded in the guest; helpers run through check
# Keyboard settings on real Hyprland 0.57 (the Lua config, Prime's bridge reading
# the .conf block): shortcuts changed through the Settings toolbox inside the
# signed-in session, read back from Hyprland itself (hyprctl binds), and pressed
# on the guest's virtual keyboard through QEMU — the new keys open the app, the
# old ones do nothing. Then the Settings recorder: Super+L pressed into it is
# recorded, not obeyed (the desktop's shortcuts are paused while it listens), and
# after Esc the same keys lock the screen again. Layouts and key repeat are read
# back from Hyprland's own input state. On a disposable Prime guest (signed in on
# seat 0, the working tree's layer/ copied in); its fixture password only.
#   PRIME_KEYBOARD_GUEST=path/to/standard bash tests/vm/keyboard/hyprland.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
G="${PRIME_KEYBOARD_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/results.txt"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/tmp/kb-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/kb-check.out | head -12; fi; }
qemu() { (cd "$dir" && python3 control.py "$@"); }
gs() { # a command in the guest with the signed-in session's environment
    "$G" ssh "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
        export WAYLAND_DISPLAY=\$(ls /run/user/1000 | grep -m1 '^wayland-[0-9]*\$') HYPRLAND_INSTANCE_SIGNATURE=\$(ls /run/user/1000/hypr | head -1)
        S=\$(loginctl list-sessions --no-legend | awk '\$4 == \"seat0\" && \$3 != \"sddm\" {print \$1}')
        P=~/.local/share/prime-linux/layer/bin; $1"; }
inside() { # run inside Hyprland, i.e. in the signed-in session, the way Settings does
    gs "rm -f /tmp/in.rc; \$P/prime-hypr dispatch exec \"bash -c '$1 >/tmp/in.out 2>&1; echo \\\$? >/tmp/in.rc'\" >/dev/null
        for i in \$(seq 100); do [ -s /tmp/in.rc ] && break; sleep .2; done; cat /tmp/in.out; [ \"\$(cat /tmp/in.rc)\" = 0 ]"; }
tool() { # a Settings toolbox call, inside the session (it reloads Hyprland there)
    printf 'PRIME_CONFIRM_ANSWER=yes %s/prime-settings run %s %q | tee /tmp/tool.json | jq -e .ok >/dev/null\n' \
        "\$HOME/.local/share/prime-linux/layer/bin" "$1" "$2" | "$G" ssh 'cat > /tmp/tool.sh'
    inside "bash /tmp/tool.sh"; }
binds() { # what Hyprland has on these keys now: "description" lines (modmask: Super 64, Ctrl 4, Alt 8, Shift 1)
    gs "hyprctl -j binds | jq -r '.[] | select(.submap == \"\" and .modmask == $1 and (.key | ascii_downcase) == \"$2\") | .description'"; }
has_bind() { [ "$(binds "$1" "$2")" = "$3" ]; }
no_bind() { [ -z "$(binds "$1" "$2")" ]; }
files_open() { [ "$(gs 'hyprctl -j clients | jq "[.[] | select(.class | test(\"nemo\"; \"i\"))] | length"')" -ge 1 ]; }
close_files() { gs 'pkill -x nemo; sleep 1; true' >/dev/null; }
wait_for() { local s=$1; shift; for _ in $(seq "$s"); do "$@" 2>/dev/null && return 0; sleep 1; done; return 1; }
locked() { gs 'pidof hyprlock >/dev/null || pgrep -f "[p]rime-screensaver --lock" >/dev/null'; }
unlocked() { gs '! pidof hyprlock >/dev/null && ! pgrep -f "[p]rime-screensaver --lock" >/dev/null'; }
rec() { gs 'cat /tmp/rec.json 2>/dev/null'; }
rec_has() { rec | jq -e "$1" >/dev/null; }
layout() { gs "hyprctl -j devices | jq -r '[.keyboards[] | select(.main)][0].active_keymap'"; }

# a clean start: the welcome window closed, nothing changed, Files closed
gs 'pkill -f "[p]rime-welcome"; true' >/dev/null
tool reset_shortcut '{"shortcut":"all"}' >/dev/null
close_files
check "Hyprland starts with Files on Super+E" has_bind 64 e Files
qemu hot-meta_l-e wait-3 >/dev/null
check "…and pressing Super+E on the keyboard opens Files" wait_for 8 files_open
close_files

# ── move a shortcut ───────────────────────────────────────────────────
check "Files → Super+Y, through the Settings toolbox in the session" tool set_shortcut '{"shortcut":"Super+E","keys":"Super+Y"}'
check "Hyprland now has Files on Super+Y" has_bind 64 y Files
check "…and nothing on Super+E" no_bind 64 e
qemu hot-meta_l-e wait-4 >/dev/null
if files_open; then fail "Super+E still opened Files"; close_files; else pass "Super+E pressed: Files did not open"; fi
qemu hot-meta_l-y wait-3 >/dev/null
check "Pressing Super+Y opens Files" wait_for 8 files_open
close_files
gs '$P/prime-hypr reload >/dev/null 2>&1 || hyprctl reload >/dev/null; sleep 2'
moved() { has_bind 64 y Files && no_bind 64 e; }
check "After a Hyprland reload Files is still on Super+Y, not Super+E" moved

# ── swap, turn off, reset ─────────────────────────────────────────────
refused() { ! tool "$@" && grep -q "$REASON" <(gs 'cat /tmp/tool.json'); }
REASON="already does 'Web browser'"
check "Without replace, Super+B for Files is refused (it's the Web browser's)" refused set_shortcut '{"shortcut":"Super+E","keys":"Super+B"}'
check "…and Hyprland still has the Web browser on Super+B" has_bind 64 b "Web browser"
check "With replace: Files on Super+B" tool set_shortcut '{"shortcut":"Super+E","keys":"Super+B","replace":true}'
swapped() { has_bind 64 b Files && no_bind 64 y &&
    [ -z "$(gs "hyprctl -j binds | jq -r '.[] | select(.description == \"Web browser\") | .key'")" ]; }
check "…Hyprland: Super+B is Files, the Web browser has no keys, Super+Y is free" swapped
check "Turn off Screenshot a region (Print)" tool set_shortcut '{"shortcut":"Print","keys":""}'
check "…Hyprland has nothing on Print" no_bind 0 print
REASON="can't be turned off"
check "Lock screen can't be turned off" refused set_shortcut '{"shortcut":"Super+L","keys":""}'
check "…and stays on Super+L" has_bind 64 l "Lock screen"
check "Reset all" tool reset_shortcut '{"shortcut":"all"}'
usual() { has_bind 64 e Files && has_bind 64 b "Web browser" && has_bind 0 print "Screenshot a region"; }
check "…Hyprland is back to Files on Super+E, the Web browser on Super+B, the screenshot on Print" usual
qemu hot-meta_l-e wait-3 >/dev/null
check "…and Super+E opens Files again" wait_for 8 files_open
close_files

# ── your own shortcut ─────────────────────────────────────────────────
check "Your own: Super+Alt+N opens Files (an app, by name)" tool add_shortcut '{"keys":"Super+Alt+N","action":"app","target":"nemo"}'
qemu hot-meta_l-alt-n wait-3 >/dev/null
check "…pressing Super+Alt+N opens it" wait_for 8 files_open
close_files
check "Remove it" tool remove_shortcut '{"keys":"Super+Alt+N"}'
check "…Hyprland has nothing on Super+Alt+N" no_bind 72 n

# ── the recorder in Settings ──────────────────────────────────────────
"$G" ssh 'cat > /tmp/recorder.py' < "$here/recorder.py"
gs 'rm -f /tmp/rec.json /tmp/rec.stop; $P/prime-hypr dispatch exec "python3 /tmp/recorder.py $HOME/.local/share/prime-linux/layer >/tmp/rec.log 2>&1" >/dev/null'
check "Settings opens Keyboard shortcuts → Files: the recorder comes up" wait_for 30 rec_has '.dialog'
# started from a script, nothing has given these windows the keyboard: a click does, as a person's would
qemu click-640-369 wait-1 >/dev/null
check "…with the keyboard, listening, and the desktop's shortcuts paused" wait_for 6 rec_has '.active and .paused == ["pause"]'
qemu hot-meta_l-l wait-2 >/dev/null
check "Super+L pressed into the recorder is recorded as Super+L" wait_for 6 rec_has '.caps == ["<Super>l"]'
check "…it says the lock screen's keys can't be taken" rec_has '.note | test("everyone needs")'
check "…and the screen did NOT lock" unlocked
(cd "$dir" && ./standard frame keyboard-recorder-vm)
qemu key-esc wait-2 >/dev/null
check "Esc cancels: the recorder closes and the desktop's shortcuts are back" wait_for 6 rec_has '(.dialog | not) and .paused == ["pause", "resume"]'
qemu click-500-771 wait-2 >/dev/null     # the Files row in Keyboard shortcuts, clicked
check "Clicking Files in the list opens the recorder with the keyboard straight away" wait_for 6 rec_has '.dialog and .active and .paused[-1] == "pause"'
qemu hot-meta_l-shift-y wait-2 >/dev/null
check "…Super+Shift+Y pressed into it is recorded" wait_for 6 rec_has '.caps == ["<Super><Shift>y"]'
qemu key-esc wait-2 >/dev/null
closed_clean() { rec_has '(.dialog | not) and .paused[-1] == "resume"' && has_bind 64 e Files; }
check "…Esc: closed, shortcuts back, nothing changed (Files still on Super+E)" wait_for 6 closed_clean
gs 'touch /tmp/rec.stop'
qemu hot-meta_l-l wait-3 >/dev/null
check "Now Super+L locks the screen again" wait_for 10 locked
(cd "$dir" && ./standard frame keyboard-locked-after)
for _ in 1 2 3; do       # screen saver → a key; password screen → the password
    unlocked && break
    gs 'pgrep -f "[p]rime-screensaver --lock"' >/dev/null && qemu key-shift wait-3 >/dev/null
    gs 'pidof hyprlock' >/dev/null && qemu unlock wait-4 >/dev/null
    sleep 2
done
check "…unlocked again with the password" wait_for 10 unlocked

# ── layouts and repeat ────────────────────────────────────────────────
check "Layouts English (US) + German, through the toolbox" tool change_setting '{"setting":"keyboard_layout","value":"us,de"}'
option() { grep -qx "$2" <<<"$(gs "hyprctl getoption input:$1")"; }
on_layout() { grep -qx "$1" <<<"$(layout)"; }
check "…Hyprland's keyboard has both" option kb_layout "str: us,de"
check "…starting on English (US)" on_layout "English (US)"
qemu hot-meta_l-ctrl-spc wait-2 >/dev/null
check "Super+Ctrl+Space switches the keyboard to German" wait_for 5 on_layout German
qemu hot-meta_l-ctrl-spc wait-2 >/dev/null
check "…and again back to English (US)" wait_for 5 on_layout "English (US)"
tool change_setting '{"setting":"keyboard_layout","value":"us"}' >/dev/null
check "Repeat delay 400 ms" tool change_setting '{"setting":"key_repeat_delay","value":400}'
check "Repeat speed 40 a second" tool change_setting '{"setting":"key_repeat_rate","value":40}'
repeat_is() { option repeat_delay "int: $1" && option repeat_rate "int: $2"; }
check "…Hyprland's input has repeat_delay 400 and repeat_rate 40" repeat_is 400 40
tool reset_settings '{"section":"keyboard"}' >/dev/null
echo "results in $out/results.txt"
exit $((fails > 0))

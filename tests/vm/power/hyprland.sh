#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2329  # guest commands are expanded in the guest; helpers run through check
# The half of the Power & Battery proof that needs real Hyprland: hypridle's
# "wait for the lock before sleeping" (inhibit_sleep = 3) and the lock hooks run
# only on Hyprland's own lock notification. On a disposable Prime guest (signed in
# on seat 0, made by tests/vm/run.sh prime, the working tree's layer/ copied in),
# with timers set through the Settings toolbox inside the session, real sleep
# (ACPI S3) and a wake from the QEMU monitor; passwords are typed on the guest's
# virtual keyboard (the disposable guest's fixture password only).
#   PRIME_POWER_GUEST=path/to/standard bash tests/vm/power/hyprland.sh
# "standard" is the guest's control script (ssh | control | frame), as in tests/vm/.work/autowake.
set -uo pipefail
G="${PRIME_POWER_GUEST:?the guest control script}"; dir="$(dirname "$G")"
out="$dir/evidence"; mkdir -p "$out"; : > "$out/results.txt"
fails=0
pass() { echo "PASS  $1" | tee -a "$out/results.txt"; }
fail() { echo "FAIL  $1" | tee -a "$out/results.txt"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/tmp/power-check.out 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' /tmp/power-check.out | head -12; fi; }
qemu() { (cd "$dir" && python3 control.py "$@"); }
gs() { # a command in the guest with the signed-in session's environment
    "$G" ssh "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
        export WAYLAND_DISPLAY=\$(ls /run/user/1000 | grep -m1 '^wayland-[0-9]*\$') HYPRLAND_INSTANCE_SIGNATURE=\$(ls /run/user/1000/hypr | head -1)
        S=\$(loginctl list-sessions --no-legend | awk '\$4 == \"seat0\" && \$3 != \"sddm\" {print \$1}')
        P=~/.local/share/prime-linux/layer/bin; $1"; }
inside() { # run inside Hyprland, i.e. in the signed-in session, the way Settings does
    gs "rm -f /tmp/in.rc; \$P/prime-hypr dispatch exec \"bash -c '$1 >/tmp/in.out 2>&1; echo \\\$? >/tmp/in.rc'\" >/dev/null
        for i in \$(seq 100); do [ -s /tmp/in.rc ] && break; sleep .2; done; cat /tmp/in.out; [ \"\$(cat /tmp/in.rc)\" = 0 ]"; }
timer() { # one idle timer through the toolbox, run inside the session (it restarts hypridle there)
    printf '%s/prime-settings run change_setting %q\n' "\$HOME/.local/share/prime-linux/layer/bin" \
        "{\"setting\":\"$1\",\"value\":$2}" | "$G" ssh 'cat > /tmp/timer.sh'
    inside "bash /tmp/timer.sh"; }
locked() { gs 'pidof hyprlock >/dev/null && [ "$(loginctl show-session $S -p LockedHint --value)" = yes ]'; }
saver() { gs 'pgrep -f "[p]rime-screensaver --lock" >/dev/null'; }
unlocked() { gs '! pidof hyprlock >/dev/null && ! pgrep -f "[p]rime-screensaver --lock" >/dev/null && [ "$(loginctl show-session $S -p LockedHint --value)" = no ]'; }
unlock() { qemu unlock wait-4; }
wait_for() { local s=$1; shift; for _ in $(seq "$s"); do "$@" 2>/dev/null && return 0; sleep 1; done; return 1; }
locked_before_sleep() { # both on the wall clock: hyprlock's start (boot time + its age) and the kernel's last "PM: suspend entry"
    gs 'e=$(sudo journalctl -k -b -o short-unix --no-pager -g "PM: suspend entry" | tail -1 | cut -d" " -f1)
    s=$(awk "{print \$22}" /proc/$(pidof hyprlock | cut -d" " -f1)/stat); hz=$(getconf CLK_TCK); bt=$(awk "/^btime/{print \$2}" /proc/stat)
    echo "hyprlock started $(date -d @$(awk "BEGIN{print int($bt+$s/$hz)}") +%T), last suspend entry $(date -d @${e%.*} +%T)"
    awk "BEGIN{exit !($bt+$s/$hz < $e)}"'; }
network_back() { gs '[ "$(nmcli networking connectivity)" = full ]'; }
sleep_wake() { # wait for the guest to go to sleep by itself, then wake it
    wait_for "$1" sh -c "[ \"\$(cd '$dir' && python3 control.py state)\" = suspended ]" || { fail "it went to sleep (QEMU: suspended)"; return 1; }
    pass "it really went to sleep (QEMU: suspended)"; sleep 4; qemu wake wait-6 >/dev/null; }

# a clean start: unlocked, Keep awake off, nothing but the lock timer
timer idle_lock 600 >/dev/null; timer idle_dim 0; timer idle_screen_off 0; timer idle_suspend 0
for _ in 1 2 3; do       # screen saver → a key; password screen → the password; until it is open
    unlocked && break
    if saver; then qemu key-shift wait-3 >/dev/null; fi
    if gs 'pidof hyprlock' >/dev/null; then unlock; fi
    sleep 2
done
inside "\$P/prime-toggle idle off" >/dev/null
check "Lock after 20 s, set in the signed-in session through the toolbox (hypridle restarted on it)" timer idle_lock 20
gs 'pgrep -a hypridle; grep -c listener ~/.config/hypr/hypridle.conf' > "$out/hypridle.txt"
check "The desktop is unlocked to begin with" unlocked
t0=$(date +%s)
# Prime's lock: the screen saver first (no shortcuts behind it); any key brings the password screen
wait_for 60 saver; took=$(( $(date +%s) - t0 ))
check "Left alone, hypridle starts the lock: the Prime screen saver comes up" saver
check "…after about the 20 s chosen (${took} s)" test "$took" -ge 15 -a "$took" -le 40
(cd "$dir" && ./standard frame power-timer-saver)
qemu key-shift wait-3 >/dev/null
check "A key at the screen saver gives the password screen: hyprlock up, logind marks the session locked" wait_for 15 locked
(cd "$dir" && ./standard frame power-timer-lock)
unlock
check "Typing the password unlocks it (logind: not locked)" wait_for 10 unlocked

check "Keep awake on, from inside the session" inside "\$P/prime-toggle idle on"
check "…a real idle inhibitor (Prime, idle, block)" gs 'systemd-inhibit --list --no-pager | grep -E "Prime.*idle.*block"'
check "…and hypridle is still running" gs 'pidof hypridle'
sleep 40
check "40 s later it still hasn't locked" unlocked
gs '$P/prime-hypr dispatch exec "systemctl suspend"' >/dev/null   # nothing waits on a guest going to sleep
sleep_wake 30 && {
    check "Sleep with Keep awake on: locked BEFORE the kernel suspended (hyprlock earlier than 'PM: suspend entry')" locked_before_sleep
    check "Awake: still locked, logind agrees" locked
    (cd "$dir" && ./standard frame power-wake-locked)
    check "The network is back by itself after waking (NetworkManager: full connectivity)" wait_for 40 network_back
}
unlock; wait_for 10 unlocked
check "Keep awake off" inside "\$P/prime-toggle idle off"
check "…its inhibitor is gone" gs '! systemd-inhibit --list --no-pager | grep -q Prime'

timer idle_lock 0
check "Sleep after 30 s (no lock timer), set in the session" timer idle_suspend 30
sleep_wake 90 && {
    check "Sleep after 30 s slept by itself, and locked first" locked_before_sleep
    check "Awake: locked" locked
    check "The network is back after this sleep too" wait_for 40 network_back
}
unlock; wait_for 10 unlocked
timer idle_suspend 0 >/dev/null; timer idle_lock 600 >/dev/null; timer idle_screen_off 1200 >/dev/null; timer idle_dim 540 >/dev/null
echo "results in $out/results.txt"
exit $((fails > 0))

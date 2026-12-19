#!/usr/bin/env bash
# shellcheck disable=SC2329  # helpers are called through check and wait_for
# One step of the Power & Battery proof, inside the disposable guest: bash steps.sh STEP
# The desktop runs in the logind session session.sh holds; every check reads the
# real result (hyprlock running, logind's LockedHint and inhibitors, the kernel's
# own sleep log, NetworkManager, logind's lid settings) and appends PASS/FAIL to ~/results.txt.
set -uo pipefail
P=~/prime/layer/bin
fails=0
check() {  # check "what it proves" command...
    local what=$1; shift
    if "$@" >/tmp/check.out 2>&1; then echo "PASS  $what" | tee -a ~/results.txt
    else echo "FAIL  $what" | tee -a ~/results.txt; sed 's/^/      /' /tmp/check.out | head -20; fails=$((fails + 1)); fi
}
insession() {  # run a command inside the desktop's session
    rm -f ~/ctl/out; printf '%s\n' "$*" > ~/ctl/run
    for _ in $(seq 150); do [ -e ~/ctl/out ] && break; sleep .2; done
    cat ~/ctl/out; [ "$(tail -1 ~/ctl/out)" = rc=0 ]
}
restart() { local was; was=$(cat ~/ctl/started); touch ~/ctl/restart
    for _ in $(seq 100); do [ "$(cat ~/ctl/started)" != "$was" ] && return 0; sleep .2; done; return 1; }
timer() { $P/prime-settings run change_setting "{\"setting\":\"$1\",\"value\":$2}" >/dev/null; }
# Locked: hyprlock is running and has its lock surface up (it only gets one once the
# compositor has locked the session). logind's LockedHint is set by on_lock_cmd, which
# hypridle runs on Hyprland's own lock notification — sway has none, so it isn't checked here.
locked() { pidof hyprlock >/dev/null && grep -q 'Configuring surface' ~/ctl/hypridle.log; }
not_locked() { ! pidof hyprlock >/dev/null; }
wait_for() { local s=$1; shift; for _ in $(seq "$((s * 5))"); do "$@" && return 0; sleep .2; done; return 1; }
network_back() { [ "$(nmcli -t -f STATE general)" = connected ] && curl -s -o /dev/null -m 10 https://archlinux.org; }
lid_is() { [ "$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandleLidSwitch)" = "s \"$1\"" ] &&
           [ "$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandleLidSwitchExternalPower)" = "s \"$2\"" ]; }
settings_reads() {  # what Settings itself reads from logind
    local got; got=$(python3 -c "import runpy; print(*runpy.run_path('$P/prime-system-settings', run_name='x')['lid_actions']())")
    echo "Settings reads: $got"; [ "$got" = "$1 $2" ]
}
lid_raw() { busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "$1"; }
case "$1" in
lock-timer)
    timer idle_dim 0; timer idle_screen_off 0; timer idle_suspend 0; timer idle_lock 20
    check "Settings' timers are in hypridle.conf (lock after 20 s, nothing else)" sh -c \
        "grep -q 'timeout = 20' ~/.config/hypr/hypridle.conf && ! grep -q 'systemctl suspend' ~/.config/hypr/hypridle.conf"
    restart
    check "The desktop starts unlocked" not_locked
    t0=$(date +%s)
    wait_for 50 locked; took=$(( $(date +%s) - t0 ))
    check "Left alone, the real hypridle locks it: hyprlock is up with its lock surface" locked
    check "…after the 20 seconds chosen, not before (${took} s)" test "$took" -ge 15 -a "$took" -le 30
    ;;
keep-awake)
    restart
    check "Keep awake switches on" insession "$P/prime-toggle idle on"
    check "It is a real idle inhibitor held by logind (who: Prime, what: idle, mode: block)" sh -c \
        "systemd-inhibit --list --no-pager | grep -E 'Prime.*idle.*block'"
    check "hypridle is still running (it is what locks before sleep)" pidof hypridle
    sleep 40
    check "40 s later the screen still hasn't locked" not_locked
    check "Settings reads Keep awake as on" sh -c "test \"\$($P/prime-toggle status idle)\" = on"
    ;;
sleep-now)   # Sleep chosen from the power menu, Keep awake still on (nothing waits on a guest going to sleep)
    rm -f ~/ctl/out; echo "sleep 1; systemctl suspend" > ~/ctl/run ;;
after-wake)   # (locking before sleep needs Hyprland's lock notification: proven by hyprland.sh)
    check "Awake again after Sleep with Keep awake on" pidof hypridle
    check "The network comes back by itself after waking (NetworkManager connected, a web page loads)" wait_for 40 network_back
    check "Keep awake switches off" insession "$P/prime-toggle idle off"
    check "Its inhibitor is gone" sh -c "! systemd-inhibit --list --no-pager | grep -q Prime"
    ;;
lid)
    echo "logind before any change: $(lid_raw HandleLidSwitch), plugged in $(lid_raw HandleLidSwitchExternalPower)"
    check "Settings reads logind's default: sleep on battery and plugged in" settings_reads sleep sleep
    check "Through real pkexec and polkit, prime-lid sets lock / keep running" pkexec /usr/local/lib/prime-linux/prime-lid set lock nothing
    check "logind applies it at once (HandleLidSwitch=lock, ExternalPower=ignore)" lid_is lock ignore
    check "Settings reads it back" settings_reads lock nothing
    check "A value that isn't offered is refused, nothing changes" sh -c \
        "pkexec /usr/local/lib/prime-linux/prime-lid set hibernate sleep; test \$? -eq 2"
    check "…logind unchanged" lid_is lock ignore
    sudo sh -c 'echo "polkit.addRule(function(a, s) { if (a.id == \"org.freedesktop.policykit.exec\" && s.user == \"tester\") return polkit.Result.NO; });" > /etc/polkit-1/rules.d/90-test-pkexec.rules'; sleep 1.5
    check "Refused by polkit: pkexec says not authorized (127), nothing changes" sh -c \
        "pkexec /usr/local/lib/prime-linux/prime-lid set sleep sleep; test \$? -eq 127"
    check "…logind unchanged" lid_is lock ignore
    sudo sh -c 'echo "polkit.addRule(function(a, s) { if (a.id == \"org.freedesktop.policykit.exec\" && s.user == \"tester\") return polkit.Result.YES; });" > /etc/polkit-1/rules.d/90-test-pkexec.rules'; sleep 1.5
    ;;
after-reboot)
    check "After a restart the lid setting holds" lid_is lock ignore
    check "The timers hold (lock after 20 s still in hypridle.conf)" grep -q 'timeout = 20' ~/.config/hypr/hypridle.conf
    check "prime-lid default goes back to logind's own setting" pkexec /usr/local/lib/prime-linux/prime-lid default
    echo "logind after default: $(lid_raw HandleLidSwitch), plugged in $(lid_raw HandleLidSwitchExternalPower)"
    check "…and Settings reads sleep / sleep again" settings_reads sleep sleep
    ;;
esac
exit $((fails > 0))

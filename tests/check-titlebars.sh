#!/usr/bin/env bash
# tests/check-titlebars.sh — window title bars come back by themselves after a Hyprland
# update: at login, a build that no longer loads is rebuilt without anyone asking. And
# where sudo needs a password, nothing at login or on the timer may try one: hyprpm's
# plain sudo calls locked the account on a fresh Arch install (2027-01-01).
# Stand-ins for hyprpm, hyprctl, sudo and notify-send; nothing is built or downloaded.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
export XDG_RUNTIME_DIR="$T/run" XDG_STATE_HOME="$T/state" XDG_CONFIG_HOME="$T/home/.config"
mkdir -p "$XDG_RUNTIME_DIR"
F="$T/bin"; mkdir -p "$F" "$T/home"
cat > "$F/hyprpm" <<EOF
#!/bin/sh
S="$T"
echo "\$*" >> "\$S/calls"
# like the real one: administrator rights through plain sudo, dropped after each command
root() { sudo echo hyprland >/dev/null || { echo "Failed to run a superuser cmd" >&2; exit 1; }; }
[ -d "\$S/cache/\$(id -un)/headersRoot" ] || { root; mkdir -p "\$S/cache/\$(id -un)/headersRoot"; }
case "\$1" in update|add|enable|remove) root; trap 'sudo -k' EXIT ;; esac
case "\$1" in
  list)   [ -e "\$S/enabled" ] && printf 'Repository hyprland-plugins:\n  Plugin hyprbars\n    enabled: true\n'; [ -e "\$S/added" ] && [ ! -e "\$S/enabled" ] && printf 'Repository hyprland-plugins:\n  Plugin hyprbars\n    enabled: false\n'; exit 0 ;;
  update) touch "\$S/built"; rm -f "\$S/stale" ;;
  add)    touch "\$S/added" ;;
  enable) touch "\$S/enabled" ;;
  reload) [ -e "\$S/enabled" ] && [ ! -e "\$S/stale" ] && touch "\$S/loaded"; exit 0 ;;
esac
EOF
printf '#!/bin/sh\n[ "$1 $2" = "plugin list" ] && [ -e "%s/loaded" ] && echo "Plugin hyprbars by Vaxry"\nexit 0\n' "$T" > "$F/hyprctl"
printf '#!/bin/sh\necho "$*" >> "%s/notes"\n' "$T" > "$F/notify-send"
# sudo: "nopass" on the desktop, a password on plain Arch. ATTEMPT is what pam_faillock
# counts. A password is remembered per session, as sudo does, until -k.
cat > "$F/sudo" <<EOF
#!/bin/bash
S="$T"; echo "\$*" >> "\$S/sudo-calls"
ticket="\$S/ticket-\$(ps -o sid= -p \$\$ | tr -d ' ')"
[ "\$*" = -k ] && { rm -f "\$ticket"; exit 0; }
n=0 a=0
while [[ "\${1:-}" == -[nAv] ]]; do case \$1 in -n) n=1 ;; -A) a=1 ;; esac; shift; done
if [ ! -e "\$S/nopass" ] && [ ! -e "\$ticket" ]; then
    [ \$n = 1 ] && { echo "sudo: a password is required" >&2; exit 1; }
    echo "\$n\$a \$*" >> "\$S/ATTEMPT"
    [ \$a = 1 ] && [ "\$("\$SUDO_ASKPASS")" = right ] || exit 1
    touch "\$ticket"
fi
[ \$# = 0 ] || exec "\$@"
EOF
chmod +x "$F"/*
touch "$T/nopass"; export PRIME_HYPRPM_CACHE="$T/cache"
mkdir -p "$T/cache/$(id -un)/headersRoot"
tb() { rm -f "$T/calls" "$T/notes" "$T/loaded"; HOME="$T/home" HYPRLAND_INSTANCE_SIGNATURE=test PATH="$F:$PATH" timeout 30 bash "$REPO/layer/bin/prime-titlebars"; }

touch "$T/enabled"; tb
ck "built and loading: login just loads them (nothing rebuilt)" "! grep -q '^update' '$T/calls' && [ -e '$T/loaded' ] && [ ! -s '$T/notes' ]"
mkdir -p "$T/home/.config/prime"; touch "$T/home/.config/prime/welcome-done"
touch "$T/stale"; tb
ck "after a Hyprland update the old build doesn't load: rebuilt at login" "grep -q '^update' '$T/calls' && [ -e '$T/loaded' ]"
ck "… and it says why, in words, once; success is silent"         "grep -q 'Hyprland was updated' '$T/notes' && [ \"\$(wc -l < '$T/notes')\" = 1 ]"
ck "hyprpm is never asked to post its own notices"                "! grep -q 'reload -n' '$T/calls'"
rm -f "$T/home/.config/prime/welcome-done" "$T/enabled" "$T/added" "$T/stale"; tb
ck "first login: added, enabled, loaded"                          "grep -q '^add' '$T/calls' && grep -q '^enable hyprbars' '$T/calls' && [ -e '$T/loaded' ]"
ck "… with Welcome still open: no notices about it at all"        "[ ! -s '$T/notes' ]"
missing_manager() (
    command() { if [ "$*" = "-v hyprpm" ]; then return 1; fi; builtin command "$@"; }
    export -f command
    ! tb && grep -q 'Title bars unavailable' "$T/notes"
)
ck "missing plugin manager is reported as a failure" missing_manager

echo "== sudo needs a password (plain Arch)"
ABI=abi-one
printf '#!/bin/sh\ncase "$1" in version) printf "Hyprland 0.57.2 at commit abc123\\nVersion ABI string: %%s\\n" "$(cat "%s/abi")" ;; plugin) [ -e "%s/loaded" ] && echo "Plugin hyprbars by Vaxry" ;; esac\nexit 0\n' "$T" "$T" > "$F/hyprctl"
echo "$ABI" > "$T/abi"
NEED="$XDG_STATE_HOME/prime/titlebars-need-password"
# a layer copy, so the windows Prime opens can be stand-ins
L="$T/layer"; cp -a "$REPO/layer" "$L"
printf '#!/bin/sh\necho "$PRIME_ASKPASS_REASON" >> "%s/asked"\ncat "%s/answer" 2>/dev/null\n' "$T" "$T" > "$L/bin/prime-askpass"
printf '#!/bin/sh\necho "$*" >> "%s/notes"\n' "$T" > "$L/bin/prime-notify"
fresh() { rm -rf "$T/cache" "$T"/ticket-* "$T"/{nopass,enabled,added,stale,loaded,calls,notes,asked,ATTEMPT,sudo-calls,answer,built} "$NEED" "$XDG_STATE_HOME/prime"/hypr*; mkdir -p "$T/cache/$(id -un)"; }
go() { HOME="$T/home" HYPRLAND_INSTANCE_SIGNATURE=test PATH="$F:$PATH" timeout 60 bash "$@"; }
no_attempt() { [ ! -e "$T/ATTEMPT" ] && ! grep -qv '^-n ' "$T/sudo-calls"; }

fresh; go "$L/bin/prime-titlebars"; rc=$?
ck "first login: no password attempt, hyprpm never run"      "no_attempt && [ ! -e '$T/calls' ]"
ck "… it stops and leaves a note for the health check"       "[ $rc = 3 ] && [ -e '$NEED' ] && [ ! -s '$T/notes' ]"
rm -f "$T/sudo-calls"; go "$L/bin/prime-hyprpm-doctor" --if-version-changed; rc=$?
ck "timer after that login: sudo isn't even called"          "[ $rc = 0 ] && [ ! -e '$T/sudo-calls' ] && [ ! -e '$T/calls' ]"
fresh; go "$L/bin/prime-hyprpm-doctor" --if-version-changed; rc=$?
ck "timer first: no attempt, no failed unit, note left"      "[ $rc = 0 ] && no_attempt && [ ! -e '$T/calls' ] && [ -e '$NEED' ]"
fresh; go "$L/bin/prime-titlebars" --rebuild
ck "a rebuild started in the background: no attempt"         "no_attempt && [ ! -e '$T/calls' ]"
ck "hyprpm's own sudo never asks, even if it is run"         "rm -f '$T/calls'; . '$L/lib/hyprpm.sh'; PATH='$F':\$PATH; ! hyprpm_quiet update && [ -s '$T/calls' ] && no_attempt"
ck "nothing in the layer runs hyprpm any other way"          "! grep -rnE '(^|[|&;({]|exec) *hyprpm +(-|reload|update|add|enable|disable|list|remove|purge)' '$REPO/layer' '$REPO/install.sh' | grep -vE ':[0-9]+: *#'"

fresh; go "$L/bin/prime-titlebars"; out="$(go "$L/bin/prime-titlebars" --ask)"; rc=$?
ck "the person cancels: nothing built, one question, note kept" "[ $rc = 3 ] && [ \$(wc -l < '$T/asked') = 1 ] && [ ! -e '$T/calls' ] && [ -e '$NEED' ] && grep -q '^@bad' <<<\"\$out\""
rm -f "$T"/{ATTEMPT,sudo-calls}; go "$L/bin/prime-hyprpm-doctor" --if-version-changed; go "$L/bin/prime-titlebars"
ck "… and nothing tries again in the background"             "no_attempt && [ ! -e '$T/calls' ]"
rm -f "$T"/{asked,ATTEMPT}; echo right > "$T/answer"; out="$(go "$L/bin/prime-titlebars" --ask)"; rc=$?
ck "the person says yes: one password covers the whole build" "[ $rc = 0 ] && [ \$(wc -l < '$T/asked') = 1 ] && [ \$(wc -l < '$T/ATTEMPT') = 1 ] && [ -e '$T/loaded' ] && grep -q '^@ok' <<<\"\$out\""
ck "… the box says what it's for"                            "grep -q 'title bars' '$T/asked'"
ck "… the note is gone and the password is dropped"          "[ ! -e '$NEED' ] && ! ls '$T'/ticket-*"
printf "hash = '%s'\n" "$ABI" > "$T/cache/$(id -un)/state.toml"
rm -f "$T"/{loaded,calls,ATTEMPT,sudo-calls}; go "$L/bin/prime-titlebars"; rc=$?
ck "next login: loaded again without any password"           "[ $rc = 0 ] && [ -e '$T/loaded' ] && [ ! -e '$T/sudo-calls' ]"
echo abi-two > "$T/abi"; rm -f "$T"/{loaded,calls}; go "$L/bin/prime-titlebars"; rc=$?
ck "after a Hyprland update: no attempt, left for the person" "[ $rc = 3 ] && no_attempt && [ ! -e '$T/calls' ] && [ \"\$(cat '$NEED')\" = abi-two ]"

echo "== the health check and Welcome"
mkdir -p "$T/home/.config/prime"
doc() { (export PRIME_DOCTOR_FORCE=1 PRIME_NO_GSETTINGS=1 PRIME_NO_LIVE=1; unset WAYLAND_DISPLAY DISPLAY; go "$L/bin/prime-doctor" "$@"); }
rm -f "$T"/{sudo-calls,calls}; touch "$T/home/.config/prime/welcome-done"
for c in systemctl busctl gsettings pkill pgrep fc-list pacman findmnt; do printf '#!/bin/sh\nexit 1\n' > "$F/$c"; chmod +x "$F/$c"; done
out="$(PRIME_PANEL=1 doc)"
ck "Check and fix: Needs you, with a button"                 "grep -q '^@bad Window title bars need building' <<<\"\$out\" && grep -q '^@action Set up title bars.*prime-fix title-bars' <<<\"\$out\""
ck "… and it makes no attempt itself"                        "no_attempt && [ ! -e '$T/calls' ]"
ck "the button builds them (dry run)"                        "PRIME_FIX_DRY=1 bash '$L/bin/prime-fix' title-bars | grep -q 'prime-titlebars --ask'"
rm -f "$T"/{sudo-calls,calls,notes}; doc --login
ck "login check: says so, tries nothing"                     "grep -q 'title bars need building' '$T/notes' && no_attempt && [ ! -e '$T/calls' ]"
rm -f "$T/home/.config/prime/welcome-done" "$T/notes"; doc --login
ck "… and stays quiet about it while Welcome is open"        "! grep -qs 'title bars' '$T/notes'"
cat > "$T/offer.py" <<'EOF'
import importlib.machinery, importlib.util, subprocess, sys, time
ld = importlib.machinery.SourceFileLoader("w", sys.argv[1] + "/bin/prime-welcome")
w = importlib.util.module_from_spec(importlib.util.spec_from_loader("w", ld)); ld.exec_module(w)
if sys.argv[2] == "busy":
    w.PANEL[:] = [subprocess.Popen(["sleep", "2"])]
w.offer_title_bars()
if sys.argv[2] == "busy":
    time.sleep(1); open(sys.argv[3], "a").write("still installing\n"); w.PANEL[0].wait()
time.sleep(1.5)
EOF
printf '#!/bin/sh\necho "$*" >> "%s/fixes"\n' "$T" > "$L/bin/prime-fix"
offer() { rm -f "$T/fixes"; HOME="$T/home" HYPRLAND_INSTANCE_SIGNATURE=test python3 "$T/offer.py" "$L" "$1" "$T/fixes"; }
offer free
ck "Welcome closing offers the build"                        "[ \"\$(cat '$T/fixes')\" = title-bars ]"
offer busy
ck "… after its app install window is done"                  "[ \"\$(tr '\n' , < '$T/fixes')\" = 'still installing,title-bars,' ]"
rm -f "$NEED"; offer free
ck "… and not where nothing is waiting"                      "[ ! -e '$T/fixes' ]"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

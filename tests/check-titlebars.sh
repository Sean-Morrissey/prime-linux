#!/usr/bin/env bash
# tests/check-titlebars.sh — window title bars come back by themselves after a Hyprland
# update: at login, a build that no longer loads is rebuilt without anyone asking.
# Stand-ins for hyprpm, hyprctl and notify-send; nothing is built or downloaded.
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
chmod +x "$F"/*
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
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

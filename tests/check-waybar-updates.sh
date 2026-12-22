#!/usr/bin/env bash
# Run the bar counter and the graphical update path against disposable fixtures.
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" XDG_STATE_HOME="$T/state" PRIME_UPDATES_STATE="$T/updates"
export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export PATH="$T/bin:$PATH" WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test
unset PRIME_PANEL PRIME_NO_PANEL DISPLAY DBUS_SESSION_BUS_ADDRESS
L="$HOME/.local/share/prime-linux/layer"
mkdir -p "$T/bin" "$XDG_RUNTIME_DIR" "$PRIME_UPDATES_STATE" "$L"/{system,bin,systemd}
cache="$XDG_RUNTIME_DIR/waybar-updates.json"
stub() { printf '#!/bin/bash\n%s\n' "$2" >"$1"; chmod +x "$1"; }
stub "$T/bin/checkupdates" 'exit 2'
stub "$T/bin/flatpak" 'exit 0'
stub "$T/bin/paru" 'case $1 in -Q*) echo "test 1 -> 2";; -Sua) touch "$HOME/attempt"; exit 1;; esac'
mkdir -p "$L/system/updates"
cp layer/system/updates/prime-aur-query "$L/system/updates/"
cp layer/bin/prime-updates-count "$L/bin"
echo '{"text":"134"}' >"$cache"
touch -d '2 minutes ago' "$cache"
"$L/bin/prime-updates-count" | jq -e '.text=="134"' >/dev/null
echo '  PASS  fresh cache before update'
echo '{"seq":52,"restart":"yes"}' >"$PRIME_UPDATES_STATE/last-run.json"
"$L/bin/prime-updates-count" | jq -e '.text=="1" and (.tooltip | contains("Community: 1"))' >/dev/null
echo '  PASS  successful update supersedes cached package count'

# Model a click from the bar and stub the window so it cannot start a real update.
sed -e 's|/proc/self/cgroup|"$HOME/cgroup"|' -e 's|^STATE=/var/lib/prime-linux/updates$|STATE="$PRIME_UPDATES_STATE"|' \
    layer/bin/prime-update >"$L/bin/prime-update"
chmod +x "$L/bin/prime-update"
stub "$T/bin/systemd-run" 'printf "%s\\n" "$@"'
stub "$L/bin/prime-panel" 'echo direct'
echo '0::/app.slice/prime-bar@top.service' >"$HOME/cgroup"
"$L/bin/prime-update" >"$T/launch"
grep -Fxq -- --scope "$T/launch"
grep -Fxq "$L/bin/prime-panel" "$T/launch"
echo '  PASS  update window outlives Waybar through a separate scope'
echo '0::/app.slice/prime-dock.service' >"$HOME/cgroup"
"$L/bin/prime-update" >"$T/launch"
grep -Fxq -- --scope "$T/launch"
grep -Fxq "$L/bin/prime-panel" "$T/launch"
echo '  PASS  a direct dock update survives its service restart'
ln -s "$PWD/layer/lib" "$L/lib"
sed 's|/proc/self/cgroup|'"$HOME"'/cgroup|' layer/bin/prime-system-settings >"$L/bin/prime-system-settings"
for service in prime-dock prime-bar@top; do
    echo "0::/app.slice/$service.service" >"$HOME/cgroup"
    python3 -B "$L/bin/prime-system-settings" --page updates >"$T/launch"
    grep -Fxq -- --scope "$T/launch"
    grep -Fxq -- "$L/bin/prime-system-settings" "$T/launch"
    grep -Fxq -- --page "$T/launch"
    grep -Fxq updates "$T/launch"
    echo "  PASS  Settings opened from $service keeps its page in a separate scope"
done
echo '0::/app.slice/other.service' >"$HOME/cgroup"
[ "$("$L/bin/prime-update")" = direct ]
echo '  PASS  other launchers use the existing window path'

# Simulate the post-fetch UI without network, privileges, real services or packages.
for tool in getent hyprctl; do stub "$T/bin/$tool" 'exit 0'; done
stub "$T/bin/df" 'echo 10G'
stub "$T/bin/sudo" 'echo "RESULT ok"'
stub "$T/bin/systemctl" 'if [[ "$*" == "--user restart prime-session.target" && ! -e "$XDG_RUNTIME_DIR/waybar-updates.json" ]]; then touch "$HOME/refreshed"; fi'
stub "$L/system/install-system.sh" 'exit 0'
for tool in prime-missing-packages prime-addon prime-migrate prime-theme prime-titlebars; do
    stub "$L/bin/$tool" 'exit 0'
done
stub "$L/bin/prime-panel" 'exit 1'
export PRIME_PANEL=1 PRIME_UPDATE_PHASE2=1
"$L/bin/prime-update" >"$T/result"
test -f "$HOME/refreshed"
echo '  PASS  counter invalidated before session restart'
grep -q $'^@row test\t1 -> 2' "$T/result"
echo '  PASS  review shows the package and both versions'
test ! -e "$HOME/attempt"
grep -q '^@summary Community updates are still waiting.*Restart' "$T/result"
echo '  PASS  cancelled approval leaves community apps alone and preserves restart advice'
stub "$L/bin/prime-panel" 'echo 0'
"$L/bin/prime-update" >"$T/result"
test -e "$HOME/attempt"
grep -q "^@summary Some community apps couldn't update.*Restart" "$T/result"
echo '  PASS  community failure remains visible in summary'

stub "$L/bin/prime-titlebars" 'test "$#" -eq 0 && touch "$HOME/checked-titlebars"'
stub "$T/bin/paru" 'exit 1'
stub "$T/bin/pacman" 'case "$1" in -Qq|-Qnq) echo native ;; *) exit 1 ;; esac'
"$L/bin/prime-update" >"$T/result"
test -e "$HOME/checked-titlebars"
echo '  PASS  updater checks title bars without forcing a rebuild'
grep -q '^@summary All done.*Restart' "$T/result"
echo '  PASS  panel accepts silent status 1 on a verified native-only system'
"$L/bin/prime-updates-count" --list >"$T/result"
grep -q '^@summary Everything is up to date' "$T/result"
echo '  PASS  native-only system has a complete empty list'

incomplete_community() {
    "$L/bin/prime-update" >"$T/result"
    # shellcheck disable=SC1112  # Prime's messages really use a typographic apostrophe
    grep -q '^@summary Couldn’t check community apps' "$T/result"
    if "$L/bin/prime-updates-count" --list >"$T/result"; then exit 1; fi
    grep -q '^@summary Update check incomplete' "$T/result"
    echo "  PASS  panel and counter flag $1"
}
stub "$T/bin/paru" 'echo failed >&2; exit 1'
incomplete_community 'a community query diagnostic'
stub "$T/bin/paru" 'echo "test 1 -> 2"; exit 1'
incomplete_community 'partial community results'
stub "$T/bin/paru" 'exit 124'
incomplete_community 'community timeout'
stub "$T/bin/paru" 'exit 1'
stub "$T/bin/pacman" 'echo native; if [ "$1" = -Qq ]; then echo foreign; fi'
incomplete_community 'unaccounted foreign packages'
stub "$T/bin/pacman" 'exit 1'
incomplete_community 'an unreadable package database'
stub "$T/bin/pacman" 'exit 0'
incomplete_community 'an empty package database'

stub "$T/bin/timeout" 'exit 124'
echo '{"text":"17"}' > "$cache"
# shellcheck disable=SC1112  # Prime's messages really use a typographic apostrophe
"$L/bin/prime-updates-count" --refresh | jq -e '.text=="17" and .class=="yellow" and (.tooltip|contains("Couldn’t check"))' >/dev/null
grep -Fxq '{"text":"17"}' "$cache"
echo '  PASS  timeouts retain the last known count and flag it as stale'
if "$L/bin/prime-updates-count" --list >"$T/result"; then exit 1; fi
grep -q '^@summary Update check incomplete' "$T/result"
! grep -q 'Everything is up to date' "$T/result"
echo '  PASS  failed sources cannot claim an empty list'
"$L/bin/prime-updates-count" | jq -e '.class=="yellow"' >/dev/null
echo '  PASS  fast path still shows a failed recount'
stub "$T/bin/timeout" 'shift; exec "$@"'
stub "$T/bin/paru" 'exit 0'
grep -q '^@summary Everything is up to date' < <("$L/bin/prime-updates-count" --list)
test ! -e "$cache.stale"
echo '  PASS  checkupdates exit 2 is a valid empty check'
stub "$L/bin/prime-titlebars" 'exit 1'
"$L/bin/prime-update" >"$T/result"
grep -q '^@summary Some steps need attention' "$T/result"
echo '  PASS  title bar failure remains visible in the final summary'

# The panel waits for EOF on the merged stdout/stderr pipe. Killing the
# refresh shell can leave its sleeping child alive until the next interval.
sed -n '/^cleanup() {/,/^trap cleanup EXIT/p; /while sleep 50; do/s/sleep 50/sleep 3/p' \
    layer/bin/prime-update >"$T/refresh"
grep -q 'KEEPALIVE=\$!' "$T/refresh"
cat >>"$T/refresh" <<'END'
sleep 0.2
echo '@summary Complete'
END
# Exercise the pipe even when the updater itself has already exited.
bash "$T/refresh" 2>&1 | /usr/bin/timeout 2 cat >"$T/result"
grep -Fxq '@summary Complete' "$T/result"
echo '  PASS  a sleeping privilege refresh cannot hold the result window open'

# The parts of the system update reach the window, and reduced recovery is never "All done".
sed -i 's|^ENGINE=/usr/local.*|ENGINE="$LAYER/system/updates/prime-system-update"|' "$L/bin/prime-update"
cp layer/system/updates/prime-system-update "$L/system/updates/"
stub "$T/bin/paru" 'exit 0'
stub "$L/bin/prime-titlebars" 'exit 0'
stub "$T/bin/sudo" 'echo "RESULT $(jq -r .status "$PRIME_UPDATES_STATE/last-run.json")"'
record() {   # record <status> <snapshot result> <startup recovery>
    jq -n --arg s "$1" --arg n "$2" --arg r "$3" '{seq:53, time:2147483647, status:$s, updates:4, snapshot:"42", restart:"yes",
        install:"completed", health:"passed", snapshot_result:$n, startup_recovery:$r, problems:[]}' >"$PRIME_UPDATES_STATE/last-run.json"
}
record ok created available
"$L/bin/prime-update" >"$T/result"
for row in '@ok Installed: yes, 4' '@ok Health checks: passed' '@ok Safety snapshot: created (#42)' \
           '@ok Startup recovery: available' '@note Restart: needed' '@note Your own files: no backup found'; do
    grep -Fq "$row" "$T/result"
done
grep -q '^@summary All done.' "$T/result"
echo '  PASS  the window shows every part of the result on its own row'
stub "$L/bin/prime-backup" 'echo "{\"last\": 1790000000.5}"'
record attention created unavailable
"$L/bin/prime-update" >"$T/result"
grep -q '^@bad Startup recovery: unavailable' "$T/result"
grep -q '^@summary Some steps need attention.*Back up your files first' "$T/result"
if grep -q 'All done' "$T/result"; then exit 1; fi
echo '  PASS  unavailable startup recovery is a warning, with a backup before the restart'
grep -q '^@note Your own files: last backed up .* 2026' "$T/result"
echo '  PASS  the last backup of personal files is shown'
PRIME_PANEL="" PRIME_NO_PANEL=1 "$L/bin/prime-update" >"$T/result"
grep -q 'Finished, with points to check above' "$T/result"
if grep -q 'Done\.' "$T/result"; then exit 1; fi
echo '  PASS  a terminal never ends on a plain Done after a warning'

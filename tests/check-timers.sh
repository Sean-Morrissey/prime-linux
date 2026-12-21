#!/usr/bin/env bash
# tests/check-timers.sh — the timetable, backup, night light and quiet hours timers
# run only while their feature is in use. Every writer of each setting switches the
# timer on or off through prime-timers; the update's
# migration does it once for existing installs; Check and fix and the session start
# put back one that should be running. A pretend systemctl keeps which timers are
# switched on and records every call; a throwaway HOME; no display, no root, no real
# service manager.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -8; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/sd"

# systemctl: enabled and active units are lines in $SD/enabled and $SD/active; every
# call is appended to $SD/calls. No user service manager while $SD/nobus exists.
cat > "$T/bin/systemctl" <<'F'
#!/usr/bin/env bash
echo "$*" >> "$SD/calls"
[ "${1:-}" = --user ] && shift
v="${1:-}"; shift
args=(); for a; do case "$a" in --*) ;; *) args+=("$a") ;; esac; done
case "$v" in
  show-environment) [ ! -e "$SD/nobus" ] ;;
  is-enabled) grep -qxF "${args[0]}" "$SD/enabled" 2>/dev/null ;;
  is-active)  grep -qxF "${args[0]}" "$SD/active" 2>/dev/null ;;
  enable)  for u in "${args[@]}"; do
               [ ! -e "$SD/$u.missing" ] || exit 1
               echo "$u" >> "$SD/enabled"; [[ " $* " == *" --now "* ]] && echo "$u" >> "$SD/active"
           done; exit 0 ;;
  stop) grep -vxF "${args[0]}" "$SD/active" > "$SD/a"; mv "$SD/a" "$SD/active" ;;
  link) [ -f "${args[0]}" ] || exit 1; rm -f "$SD/${args[0]##*/}.missing" ;;
  disable) for u in "${args[@]}"; do
               grep -vxF "$u" "$SD/enabled" > "$SD/e" 2>/dev/null; mv "$SD/e" "$SD/enabled"
               grep -qxF "$u" "$SD/active" && exit 1
               touch "$SD/$u.missing"
           done; exit 0 ;;
  *) exit 0 ;;
esac
F
for t in notify-send hyprsunset swaync-client pkill pgrep hyprctl gsettings; do printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/$t"; done
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/pacman"
printf '#!/usr/bin/env bash\necho Inter\necho "JetBrainsMono Nerd Font"\n' > "$T/bin/fc-list"
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/hyprsunset"
chmod +x "$T/bin"/*
export PATH="$T/bin:$PATH" SD="$T/sd" PRIME_TIMERS_FORCE=1 PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 PRIME_TIMETABLE_DRY=1
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE PRIME_PANEL

fresh() {   # a new throwaway HOME and a service manager with nothing switched on
    export HOME="$T/home$((++n))"
    export XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
    export XDG_RUNTIME_DIR="$HOME/.run"
    mkdir -p "$HOME/.config/prime" "$HOME/.config/hypr" "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
    : > "$HOME/.config/hypr/hyprland.conf"
    : > "$SD/enabled"; : > "$SD/active"; : > "$SD/calls"; rm -f "$SD/nobus"
}
n=0
C="$HOME/.config/prime"
on()      { grep -qxF "prime-$1.timer" "$SD/enabled" && grep -qxF "prime-$1.timer" "$SD/active"; }
off()     { ! grep -qxF "prime-$1.timer" "$SD/enabled" && ! grep -qxF "prime-$1.timer" "$SD/active"; }
started() { grep -qxF -- "--user enable --now prime-$1.timer" "$SD/calls"; }
stopped() { grep -qxF -- "--user stop prime-$1.timer" "$SD/calls" && [ ! -e "$SD/prime-$1.timer.missing" ]; }
switched() { grep -qE -- '--user (enable|disable|stop|link)' "$SD/calls"; }
running() { echo "prime-$1.timer" >> "$SD/enabled"; echo "prime-$1.timer" >> "$SD/active"; }
PT="$L/bin/prime-timers"
setting() { "$L/bin/prime-settings" run change_setting "{\"setting\":\"$1\",\"value\":\"$2\"}"; }

echo "== the session starts only the timers that are switched on"
TG="$L/systemd/prime-session.target"
ck "the session no longer pulls in the four timers itself" \
   "! grep -E '^Wants=.*prime-(timetable|backup|night-light|quiet-hours)\.timer' '$TG'"
for f in timetable backup night-light quiet-hours; do
    ck "$f: part of the session, starts with it once switched on" \
       "grep -qx 'PartOf=prime-session.target' '$L/systemd/prime-$f.timer' && grep -qx 'WantedBy=prime-session.target' '$L/systemd/prime-$f.timer'"
done
ck "each session start puts the timers right (prime-timers.service)" \
   "grep -q '^Wants=.*prime-timers.service' '$TG' && grep -qx 'ExecStart=%h/.local/share/prime-linux/layer/bin/prime-timers sync' '$L/systemd/prime-timers.service' && grep -qx 'Type=oneshot' '$L/systemd/prime-timers.service'"

echo "== prime-timers: each feature on → its timer on; off → off"
fresh; C="$HOME/.config/prime"
ck "nothing in use: nothing is switched on"                "$PT sync && ! switched"
echo '{"classes":[{"name":"Maths","day":0,"start":"09:00","end":"10:00"}],"reminders":[]}' > "$C/timetable.json"
ck "timetable with a class: enable --now"                  "$PT sync timetable && started timetable && on timetable"
ck "already right: asked again, nothing changes"           ": > '$SD/calls'; $PT sync timetable && ! switched"
echo '{"classes":[{"name":"Maths","day":0,"start":"09:00"}],"reminders":[],"remind_before":0}' > "$C/timetable.json"
ck "notes off: stop before disabling and keep the unit linked" "$PT sync timetable && stopped timetable && off timetable"
echo '{"classes":[],"reminders":[{"text":"x","at":"2026-10-05T08:00","done":false}]}' > "$C/timetable.json"
ck "a reminder still to come: on"                          "$PT sync timetable && on timetable"
echo '{"classes":[],"reminders":[{"text":"x","at":"2026-10-05T08:00","done":true}]}' > "$C/timetable.json"
ck "only reminders already sent: off"                      "$PT sync timetable && off timetable"
echo '{"id":"abc","label":"USB"}' > "$C/backup.json"
ck "backup drive chosen (automatic is on unless said): on" "$PT sync backup && started backup && on backup"
echo '{"id":"abc","label":"USB","auto":false}' > "$C/backup.json"
ck "automatic backups off: off"                            "$PT sync backup && stopped backup && off backup"
echo '{"label":"USB","auto":true}' > "$C/backup.json"
ck "no drive chosen: off"                                  "$PT sync backup && off backup"
echo '{"settings":{"night_light":"schedule","dnd_schedule":"on"}}' > "$C/settings.json"
ck "night light on a schedule: on"                         "$PT sync night-light && started night-light && on night-light"
ck "quiet hours on: on"                                    "$PT sync quiet-hours && started quiet-hours && on quiet-hours"
echo '{"settings":{"night_light":"4500","dnd_schedule":"off"}}' > "$C/settings.json"
ck "night light just on (no schedule), quiet hours off: both off" "$PT sync && off night-light && off quiet-hours"
ck "status says which are in use and running" \
   "echo '{\"settings\":{\"dnd_schedule\":\"on\"}}' > '$C/settings.json' && $PT status | grep -qxP 'quiet-hours\tyes\tno' && $PT status | grep -qxP 'timetable\tno\tno'"
ck "an unknown feature is refused"                         "! $PT sync nonsense"

fresh; C="$HOME/.config/prime"
echo '{"settings":{"dnd_schedule":"on"}}' > "$C/settings.json"
ck "run from a copy of Prime that isn't the installed one: changes nothing" \
   "! PRIME_TIMERS_FORCE= $PT sync && ! switched"
touch "$SD/nobus"
ck "no user service manager (an installer in a container): changes nothing" "! $PT sync && ! switched"

echo "== every place that changes a setting switches its timer"
fresh; C="$HOME/.config/prime"
TT="$L/bin/prime-timetable"
ck "timetable: \"remind me\" (Prime Search, the command line) → on" \
   "PRIME_NOW=2026-10-05T08:00 python3 '$TT' --remind 'Hand in the essay' 'at 8:30' && on timetable"
ck "timetable: the tick that sends the last reminder → off" \
   "PRIME_NOW=2026-10-05T08:30 python3 '$TT' --tick | grep -q essay && off timetable"
tt_save() { python3 - "$TT" "$1" <<'PY'
import importlib.machinery, importlib.util, json, sys
loader = importlib.machinery.SourceFileLoader("tt", sys.argv[1])
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("tt", loader)); loader.exec_module(m)
d = m.load(); d.update(json.loads(sys.argv[2])); m.save(d)
PY
}
ck "timetable: the window adds a class (its save) → on" \
   "tt_save '{\"classes\":[{\"name\":\"Art\",\"day\":2,\"start\":\"09:00\",\"end\":\"10:00\",\"room\":\"\"}]}' && on timetable"
ck "timetable: the window turns notes before classes off → off" "tt_save '{\"remind_before\":0}' && off timetable"
ck "timetable: …and on again → on"                              "tt_save '{\"remind_before\":10}' && on timetable"
ck "timetable: the window removes the last class → off"         "tt_save '{\"classes\":[]}' && off timetable"

PB="$L/bin/prime-backup"
echo '{"id":"abc","label":"USB","auto":false,"versions":true}' > "$C/backup.json"
ck "backup: Back up automatically on → on"   "$PB set-auto on | grep -q '\"auto\": true' && on backup"
ck "backup: Back up automatically off → off" "$PB set-auto off >/dev/null && off backup"
ck "backup: on again, then Forget the drive → off" "$PB set-auto on >/dev/null && on backup && $PB forget >/dev/null && off backup"
# choosing a drive needs one on another filesystem than the home folder
DRV="$(mktemp -d -p /dev/shm 2>/dev/null)" || DRV=""
if [ -n "$DRV" ] && [ "$(stat -c %d "$DRV")" != "$(stat -c %d "$HOME")" ]; then
    mkdir -p "$DRV/USB"
    ck "backup: choosing a drive → on" \
       "PRIME_BACKUP_MEDIA='$DRV' $PB choose '$DRV/USB' | grep -q '\"ok\": true' && on backup"
    rm -rf "$DRV"
else
    [ -n "$DRV" ] && rm -rf "$DRV"
    echo "  SKIP  backup: choosing a drive (no second filesystem for a pretend drive)"
fi

ck "night light: Settings puts it on a schedule → on"  "setting night_light schedule | grep -q '\"ok\": true' && on night-light"
ck "night light: Settings switches it off → off"       "setting night_light off | grep -q '\"ok\": true' && off night-light"
ck "night light: Undo brings the schedule back → on"   "$L/bin/prime-settings run undo_last | grep -q '\"ok\": true' && on night-light"
ck "night light: the quick switch (Quick Settings, the bar, Super+Ctrl+N) turns it on, no schedule → off" \
   "bash '$L/bin/prime-toggle' nightlight on && jq -e '.settings.night_light != \"schedule\"' '$C/settings.json' && off night-light"
ck "night light: the quick switch off from a schedule → off" \
   "setting night_light schedule >/dev/null && on night-light && bash '$L/bin/prime-toggle' nightlight off && off night-light"
ck "quiet hours: Settings → Notifications on → on"     "setting dnd_schedule on | grep -q '\"ok\": true' && on quiet-hours"
ck "quiet hours: changing the hours keeps it on"       "setting dnd_from 21 | grep -q '\"ok\": true' && on quiet-hours"
ck "quiet hours: off → off"                            "setting dnd_schedule off | grep -q '\"ok\": true' && off quiet-hours"
ck "quiet hours: Reset to defaults (Notifications) with it on → off" \
   "setting dnd_schedule on >/dev/null && on quiet-hours && $L/bin/prime-settings run reset_settings '{\"section\":\"notifications\"}' | grep -q '\"ok\": true' && off quiet-hours"
ck "restoring a saved copy of the desktop brings its timers back" \
   "setting night_light schedule >/dev/null && b=\$(basename \"\$('$L/bin/prime-desktop-backup' save mine)\" .tar.gz) && setting night_light off >/dev/null && off night-light && $L/bin/prime-settings run restore_desktop \"{\\\"backup\\\":\\\"\$b\\\"}\" | grep -q '\"ok\": true' && on night-light"
ck "a restored copy of Prime's settings (another computer, a reinstall) is caught at the next login" \
   "echo '{\"settings\":{\"dnd_schedule\":\"on\"}}' > '$C/settings.json' && off quiet-hours && $PT sync && on quiet-hours"

echo "== the update switches on only what is in use (migration)"
M="$(grep -l 'prime-timers' "$L"/migrations/*.sh | head -1)"
mig() { PRIME_LAYER="$L" PRIME_HOME="$REPO" bash -eu "$M"; }
fresh; C="$HOME/.config/prime"
echo '{"classes":[{"name":"Maths","day":0,"start":"09:00"}],"reminders":[]}' > "$C/timetable.json"
echo '{"settings":{"dnd_schedule":"on"}}' > "$C/settings.json"
for f in timetable backup night-light quiet-hours; do echo "prime-$f.timer" >> "$SD/active"; done   # all four ran with every session
ck "there is a migration that calls prime-timers" "[ -n '$M' ]"
ck "in use: the timetable and quiet hours timers are switched on" "mig && started timetable && started quiet-hours && on timetable && on quiet-hours"
ck "not in use: backup and night light are stopped"   "stopped backup && stopped night-light && off backup && off night-light"
ck "safe to run twice: the second run changes nothing" ": > '$SD/calls'; mig && ! switched"
fresh
for f in timetable backup night-light quiet-hours; do echo "prime-$f.timer" >> "$SD/active"; done
ck "a home that uses none of them: all four stopped"   "mig && stopped timetable && stopped backup && stopped night-light && stopped quiet-hours && ! grep -q -- '--user enable' '$SD/calls'"
fresh; touch "$SD/nobus"; C="$HOME/.config/prime"
echo '{"settings":{"dnd_schedule":"on"}}' > "$C/settings.json"
ck "no user service manager (installer in a container): does nothing, succeeds" "mig && ! switched"

echo "== Check and fix puts a missing timer back"
doc() { PRIME_DOCTOR_FORCE=1 PRIME_NO_PANEL=1 bash "$L/bin/prime-doctor" 2>&1; }
fresh; C="$HOME/.config/prime"
mkdir -p "$C/theme"; : > "$C/theme/colors.css"; : > "$C/theme/fonts.rasi"
echo prime_titlebar_text > "$C/theme/hyprland.conf"; echo prime_font_clock > "$C/theme/hyprlock.conf"
echo '{"id":"abc","label":"USB"}' > "$C/backup.json"
ck "automatic backups on but their timer isn't running: switched back on, in words" \
   "doc | grep -q 'Automatic backups had stopped happening on time — switched them back on' && started backup && on backup"
ck "…and the next check says they're fine"            "doc | grep -q 'Automatic backups happen on time'"
rm -f "$C/backup.json"
ck "a timer left running for nothing is switched off, without a word" \
   "doc >\"$T/d\"; stopped backup && off backup && ! grep -q 'Automatic backups' \"$T/d\""
echo '{"settings":{"night_light":"schedule"}}' > "$C/settings.json"
ck "run from a copy of Prime that isn't installed: reported, not changed" \
   "PRIME_DOCTOR_FORCE= PRIME_TIMERS_FORCE= bash '$L/bin/prime-doctor' 2>&1 | grep -q 'Night light hours aren.t happening on time' && off night-light"
touch "$SD/nobus"
ck "no user service manager: says nothing about timers" "! doc | grep -q 'on time'"

echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

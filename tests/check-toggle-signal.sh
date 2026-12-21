#!/usr/bin/env bash
# tests/check-toggle-signal.sh — the bar's Quick Settings item is redrawn when
# something changes, not by asking every 5 seconds.
#
# `prime-toggle status` reports two things: night light (hyprsunset running) and
# keep awake (prime-keep-awake.service active). Every source that changes either
# one signals the bar (signal 10), and only after the change is visible, so the
# bar reads the new state: prime-toggle on/off (keys, menu, Quick Settings,
# Settings, prime-do), the login restore, Settings' and the schedule's night light
# (prime-settings), and keep awake stopping by any route (the unit's
# ExecStopPost). hyprsunset quitting by itself can't signal: a 60 s safety
# interval covers it.
#
# Fakes for hyprsunset, pgrep, pkill, systemd-run, systemctl and notify-send keep
# their state in files; a throwaway HOME; no bar, compositor or service is touched.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/home" "$T/run" "$T/fix"; chmod 700 "$T/run"
export FIX="$T/fix"
# hyprsunset takes a moment to appear, and to go, like the real one after a fork
cat > "$T/bin/hyprsunset" <<'F'
#!/usr/bin/env bash
sleep 0.3; touch "$FIX/sunset"; echo "sunset started" >> "$FIX/log"
F
cat > "$T/bin/pgrep" <<'F'
#!/usr/bin/env bash
case " $* " in
  *" hyprsunset "*) [ -f "$FIX/sunset" ] ;;
  *) exit 0 ;;   # hypridle and anything else: already running
esac
F
cat > "$T/bin/pkill" <<'F'
#!/usr/bin/env bash
case " $* " in
  *" -RTMIN+10 "*"waybar"*) echo "bar signalled" >> "$FIX/log" ;;
  *" hyprsunset "*) ( sleep 0.3; rm -f "$FIX/sunset"; echo "sunset stopped" >> "$FIX/log" ) & ;;
  *) echo "pkill $*" >> "$FIX/log" ;;
esac
exit 0
F
cat > "$T/bin/systemd-run" <<'F'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FIX/run-args"; touch "$FIX/awake"
F
cat > "$T/bin/systemctl" <<'F'
#!/usr/bin/env bash
case " $* " in
  *" is-active "*) [ -f "$FIX/awake" ] ;;
  *" stop "*) rm -f "$FIX/awake" ;;
esac
F
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/notify-send"
printf '#!/usr/bin/env bash\necho false\n' > "$T/bin/swaync-client"
chmod +x "$T/bin"/*
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" PATH="$T/bin:$PATH"
export XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DISPLAY
TG="$L/bin/prime-toggle"
fresh() { : > "$FIX/log"; }
signalled_after() { grep -n . "$FIX/log" | awk -F: -v a="$1" '$2==a{s=$1} $2=="bar signalled" && s && $1>s{ok=1} END{exit !ok}'; }

echo "== the bar item no longer polls"
ck "Quick Settings: signal 10, at most a 60 s safety interval" \
   "python3 -c 'import json,re,sys;t=open(\"$L/default/waybar/config.jsonc\").read();t=re.sub(r\"^\\s*//.*\$\",\"\",t,flags=re.M);c=json.loads(re.sub(r\",(\\s*[}\\]])\",r\"\\1\",t));m=c[\"custom/toggles\"];sys.exit(0 if m.get(\"signal\")==10 and m.get(\"interval\",0)>=60 else 1)'"

echo "== night light from the switches"
fresh
ck "on: the bar is signalled"                       "bash $TG nightlight on && grep -q 'bar signalled' $FIX/log"
ck "…after hyprsunset is really running"            "signalled_after 'sunset started'"
ck "…so status shows it"                            "bash $TG status | grep -q 'Night light is on'"
fresh
ck "off: the bar is signalled"                      "bash $TG nightlight off && grep -q 'bar signalled' $FIX/log"
ck "…after hyprsunset is really gone"               "signalled_after 'sunset stopped'"
ck "…so status no longer shows it"                  "! bash $TG status | grep -q 'Night light'"

echo "== night light back at login"
mkdir -p "$XDG_STATE_HOME/prime"; echo 4500 > "$XDG_STATE_HOME/prime/nightlight"
fresh
ck "restore starts it and signals the bar after"   "bash $TG restore && signalled_after 'sunset started'"
rm -f "$FIX/sunset" "$XDG_STATE_HOME/prime/nightlight"
fresh
ck "no night light saved: restore stays quiet"      "bash $TG restore && ! grep -q 'bar signalled' $FIX/log"

echo "== night light from Settings and the schedule (prime-settings)"
ck "apply_night_light waits for the old hyprsunset, then signals" \
   "python3 - $L/bin/prime-settings <<'PY'
import re, sys
src = open(sys.argv[1]).read()
body = src[src.index('def apply_night_light'):]
body = body[:body.index('\ndef ', 1)]
kill, wait, sig = body.index('\"pkill\", \"-x\", \"hyprsunset\"'), body.index('\"pgrep\", \"-x\", \"hyprsunset\"'), body.index('-RTMIN+10')
sys.exit(0 if kill < wait < sig else 1)
PY"
ck "the schedule's tick goes through apply_night_light" \
   "sed -n '/--night-light-tick/,/if cmd == .list./p' $L/bin/prime-settings | grep -q 'apply_night_light('"

echo "== keep awake"
fresh
ck "on: the bar is signalled"                       "bash $TG idle on && grep -q 'bar signalled' $FIX/log && bash $TG status | grep -q 'Keep awake is on'"
ck "however it stops, the unit signals the bar"     "grep -Eq '^ExecStopPost=-/.*pkill -RTMIN\\+10 -x waybar\$' $FIX/run-args"
fresh
ck "off: the bar is signalled"                      "bash $TG idle off && grep -q 'bar signalled' $FIX/log && ! bash $TG status | grep -q 'Keep awake'"

echo
[ "$fail" -eq 0 ] && echo "ALL PASSED" || echo "$fail FAILED"
exit $((fail > 0))

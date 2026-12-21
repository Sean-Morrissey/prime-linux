#!/usr/bin/env bash
# tests/check-bar-clock.sh — the bar's clock redraws once a minute, and every
# second only while it shows seconds.
#
# Seconds are off by default, yet the clock was redrawn every second. Now the
# shipped clock has "interval": 60 (Waybar sleeps to the next multiple of the
# interval since the epoch, so the minute still turns over on time) and prime-bar
# switches it to 1 when the format or the click-to-show long format has seconds,
# including a format someone wrote. A waybar config of your own keeps its
# interval. Reads back what prime-bar builds (`prime-bar --print top`); fake
# hyprctl and waybar on PATH, a throwaway HOME, no bar is touched.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/home/.config/prime" "$T/run"; chmod 700 "$T/run"
printf '#!/usr/bin/env bash\necho "Hyprland 0.56.2"\n' > "$T/bin/hyprctl"
printf '#!/usr/bin/env bash\necho "Waybar v0.16.0"\n' > "$T/bin/waybar"
chmod +x "$T/bin"/*
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" PATH="$T/bin:$PATH" PRIME_NO_LIVE=1
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DISPLAY
S="$HOME/.config/prime/settings.json"
clock() { python3 "$L/bin/prime-bar" --print top | python3 -c "import json,sys; print(json.load(sys.stdin)['clock'].get('$1'))"; }
set_s() { printf '{"settings": %s}\n' "$1" > "$S"; }

echo "== the shipped clock"
ck "the shipped file says 60, not 1"                  "python3 -c 'import re,json,sys;t=open(\"$L/default/waybar/config.jsonc\").read();t=re.sub(r\"^\\s*//.*\$\",\"\",t,flags=re.M);c=json.loads(re.sub(r\",(\\s*[}\\]])\",r\"\\1\",t));sys.exit(c[\"clock\"][\"interval\"]!=60)'"
rm -f "$S"
ck "seconds off (the default): once a minute"         "[ \"\$(clock interval)\" = 60 ]"
set_s '{"clock_seconds": "on"}'
ck "Show seconds on: every second"                    "[ \"\$(clock interval)\" = 1 ] && clock format | grep -q '%S'"
set_s '{"clock_seconds": "on", "clock_24h": "on"}'
ck "…in 24-hour time too"                             "[ \"\$(clock interval)\" = 1 ]"
set_s '{"clock_seconds": "off"}'
ck "switched off again: back to once a minute"        "[ \"\$(clock interval)\" = 60 ]"

echo "== a format someone wrote (an add-on's clock)"
A="$HOME/.config/prime/addons.d/myclock"; mkdir -p "$A"
printf 'NAME=myclock\nTITLE="My clock"\n' > "$A/addon.conf"
echo myclock > "$HOME/.config/prime/addons"
rm -f "$S"
printf '{"modules": {"clock": {"format": "{:%%H:%%M}", "format-alt": "{:%%T}"}}}\n' > "$A/waybar-top.json"
ck "seconds only in the long format (%T): every second" "[ \"\$(clock interval)\" = 1 ]"
printf '{"modules": {"clock": {"format": "{:%%r}"}}}\n' > "$A/waybar-top.json"
ck "%r (12-hour time with seconds): every second"     "[ \"\$(clock interval)\" = 1 ]"
printf '{"modules": {"clock": {"format": "{:%%H.%%M}"}}}\n' > "$A/waybar-top.json"
ck "no seconds anywhere: once a minute"               "[ \"\$(clock interval)\" = 60 ]"
printf '{"modules": {"clock": {"format": "{:%%H.%%M}", "interval": 5}}}\n' > "$A/waybar-top.json"
ck "an interval someone chose is kept"                "[ \"\$(clock interval)\" = 5 ]"
rm -rf "$A"; : > "$HOME/.config/prime/addons"

echo "== a waybar config of your own"
mkdir -p "$HOME/.config/waybar"
python3 "$L/bin/prime-bar" --print top | python3 -c "import json,sys; c=json.load(sys.stdin); c['clock']['interval']=1; c['clock']['format']='{:%H:%M}'; print(json.dumps(c))" > "$T/own.json"
mv "$T/own.json" "$HOME/.config/waybar/config.jsonc"
ck "is left alone (its interval 1 stays)"             "[ \"\$(clock interval)\" = 1 ]"
python3 -c "import json; p='$HOME/.config/waybar/config.jsonc'; c=json.load(open(p)); c['clock']['interval']=60; c['clock']['format']='{:%H:%M:%S}'; json.dump(c,open(p,'w'))"
ck "…either way (its 60 stays, even with seconds)"    "[ \"\$(clock interval)\" = 60 ]"

echo
[ "$fail" -eq 0 ] && echo "ALL PASSED" || echo "$fail FAILED"
exit $((fail > 0))

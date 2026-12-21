#!/usr/bin/env bash
# The lock screen's clock follows Settings › Date & Time › 24-hour time.
# Real hyprlock is drawn inside a throwaway headless sway and photographed with grim —
# nothing touches this desktop's screen. Checks:
#   1. the variable hyprlock.conf uses is overridden by the theme file, and the
#      layer's default covers a theme file written before it existed;
#   2. with the real layer config and a theme built by prime_tokens, the clock is
#      drawn differently with 24-hour time on and off.
#   bash tests/check-lock-clock.sh [screenshot-dir]
# shellcheck disable=SC2016  # the $ names below are hyprlock's, written literally on purpose
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD
for t in hyprlock sway grim; do command -v "$t" >/dev/null || { echo "SKIP: $t isn't installed"; exit 0; }; done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/run" "$tmp/home/.config/prime" && chmod 700 "$tmp/run"
printf 'xwayland disable\noutput HEADLESS-1 resolution 800x600\n' > "$tmp/sway.conf"

label='general {
  hide_cursor = true
  immediate_render = true
}
animations {
  enabled = false
}
background {
  monitor =
  color = rgb(000000)
}
label {
  monitor =
  text = $prime_time
  color = rgb(ffffff)
  font_size = 90
  halign = center
  valign = center
}'
h12='$prime_time = cmd[update:1000] date +"%-I:%M"'   # as the layer default and prime_tokens write it
printf '$prime_time = $TIME\n' > "$tmp/theme.conf"
printf '%s\nsource = %s/theme.conf\n%s\n' "$h12" "$tmp" "$label" > "$tmp/override.conf"
printf '%s\nsource = %s/missing.conf\n%s\n' "$h12" "$tmp" "$label" > "$tmp/default.conf"
printf '$prime_time = $TIME\n%s\n' "$label" > "$tmp/h24.conf"
printf '%s\n%s\n' "$h12" "$label" > "$tmp/h12.conf"

theme() {   # the real theme files, built the way prime-settings builds them
    printf '{"settings": {"clock_24h": "%s"}}\n' "$1" > "$tmp/home/.config/prime/settings.json"
    python3 "$repo/layer/lib/prime_tokens.py" --generate --home "$tmp/home" --layer "$repo/layer" >/dev/null
    cp "$tmp/home/.config/prime/theme/hyprlock.conf" "$tmp/theme-$1.conf"
}
theme on
theme off

cat > "$tmp/drive.sh" <<'EOF'
set -u
cd "$1"
until [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]; do sleep .1; done
shoot() {   # shoot NAME CONFIG [HOME]
    HOME="${3:-$HOME}" hyprlock -c "$2" >"hl-$1.log" 2>&1 & local p=$!
    sleep 2.5; grim "shot-$1.png"; kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; sleep .4
}
# minute-a before the first picture: every picture compared must show the same minute
date +%H%M > minute-a
for n in override default h24 h12; do shoot "$n" "$n.conf"; done
cp theme-on.conf home/.config/prime/theme/hyprlock.conf;  shoot real-on  "$2/layer/default/hypr/hyprlock.conf" "$1/home"
cp theme-off.conf home/.config/prime/theme/hyprlock.conf; shoot real-off "$2/layer/default/hypr/hyprlock.conf" "$1/home"
date +%H%M > minute-b
EOF
# 24- and 12-hour clocks print the same digits from 10:00 to 12:59 ("10:35"), so the lock
# screens run in a time zone where it is 3 pm now (POSIX TZ signs are inverted)
off=$(( (15 - 10#$(date -u +%H) + 24) % 24 ))
if [ "$off" -le 12 ]; then zone="UTC-$off"; else zone="UTC+$((24 - off))"; fi
for _ in 1 2; do
    env -i PATH=/usr/bin:/bin HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" WLR_BACKENDS=headless WLR_RENDERER=pixman TZ="$zone" \
        WLR_LIBINPUT_NO_DEVICES=1 LANG=C.UTF-8 WAYLAND_DISPLAY=wayland-1 timeout 90 \
        bash -c 'sway -c "$1/sway.conf" >"$1/sway.log" 2>&1 & s=$!; bash "$1/drive.sh" "$1" "$2"; kill $s' _ "$tmp" "$repo"
    # the pictures are compared, so they must all show the same minute
    [ "$(cat "$tmp/minute-a")" = "$(cat "$tmp/minute-b")" ] && break
done
sum() { md5sum < "$tmp/shot-$1.png" | cut -d' ' -f1; }
n=0
pass() { n=$((n + 1)); echo "  PASS  $1"; }
fail() { echo "  FAIL  $1"; exit 1; }
for s in override default h24 h12 real-on real-off; do [ -s "$tmp/shot-$s.png" ] || fail "no picture of $s"; done
[ "$(sum h24)" != "$(sum h12)" ] || fail "24-hour and 12-hour pictures are the same"
pass "hyprlock draws the 24-hour and 12-hour clocks differently"
[ "$(sum override)" = "$(sum h24)" ] || fail "the theme file's clock format didn't win"
pass "the theme file's 24-hour choice overrides the layer default"
[ "$(sum default)" = "$(sum h12)" ] || fail "without the theme value the clock isn't 12-hour"
pass "a theme file without the value still gets a 12-hour clock, not a blank label"
if ! { grep -qx '\$prime_time = \$TIME' "$tmp/theme-on.conf" && grep -qxF "$h12" "$tmp/theme-off.conf" \
        && grep -qxF "$h12" layer/default/hypr/hyprlock.conf; }; then
    fail "prime_tokens didn't write the clock format"
fi
[ "$(sum real-on)" != "$(sum real-off)" ] || fail "the real lock screen looks the same in both formats"
pass "the real Prime lock screen draws the clock differently with 24-hour time on"
if [ -n "${1:-}" ]; then mkdir -p "$1"; cp "$tmp/shot-real-on.png" "$1/lock-24h.png"; cp "$tmp/shot-real-off.png" "$1/lock-12h.png"; fi
echo
echo "$n passed"
echo "ALL PASSED"

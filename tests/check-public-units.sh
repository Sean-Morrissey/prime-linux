#!/usr/bin/env bash
# D64: Prime's shipped user units depend only on things Prime installs, and an update
# removes links to units Prime no longer ships. Safe anywhere: the prune runs in a fake HOME.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
L="$REPO/layer"; fail=0
ck() { if eval "$2" >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }

echo "== shipped units need nothing personal"
# commands Prime links into ~/.local/bin (install.sh / prime-update)
shipped="$(grep -hoE 'prime-[a-z0-9-]+' <(sed -n '/^for c in prime-update/,/; do/p' "$L/bin/prime-update"))"
bad=""
for u in "$L"/systemd/*.service "$L"/systemd/*.timer "$L"/systemd/*.path; do
    [ -e "$u" ] || continue
    for ref in $(grep -oE '%h/\.local/bin/[A-Za-z0-9._-]+' "$u"); do
        c="${ref##*/}"; grep -qx "$c" <<<"$shipped" || bad="$bad $(basename "$u"):$c"
    done
done
ck "no unit runs or waits for a command Prime doesn't install${bad:+ ($bad)}" "[ -z '$bad' ]"

echo "== an update removes links to units Prime dropped"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/layer/systemd" "$T/home/.config/systemd/user" "$T/elsewhere"
touch "$T/layer/systemd/kept.service" "$T/elsewhere/mine.service"
U="$T/home/.config/systemd/user"
ln -s "$T/layer/systemd/kept.service" "$U/kept.service"
ln -s "$T/layer/systemd/gone.timer"   "$U/gone.timer"          # Prime dropped it
ln -s "$T/elsewhere/missing.service"  "$U/someone-elses.service" # not Prime's: leave alone
ln -s "$T/elsewhere/mine.service"     "$U/mine.service"
mkdir -p "$U/timers.target.wants"; ln -s "$U/gone.timer" "$U/timers.target.wants/gone.timer"
BLOCK="$(sed -n '/^# >>> prune dropped units/,/^# <<< prune dropped units/p' "$L/bin/prime-update")"
ck "prime-update has the prune step"         "[ -n \"\$BLOCK\" ]"
# shellcheck disable=SC2034  # read by the eval'd block
( HOME="$T/home" LAYER="$T/layer"; eval "$BLOCK" )
ck "dropped Prime unit link removed"         "[ ! -L '$U/gone.timer' ]"
ck "its enable link removed too"             "[ ! -L '$U/timers.target.wants/gone.timer' ]"
ck "current Prime unit kept"                 "[ -L '$U/kept.service' ]"
ck "someone else's links untouched"          "[ -L '$U/someone-elses.service' ] && [ -L '$U/mine.service' ]"

mkdir -p "$T/nolayer"; ln -s "$T/nolayer/systemd/x.service" "$U/x.service"
# shellcheck disable=SC2034  # read by the eval'd block
( HOME="$T/home" LAYER="$T/nolayer"; eval "$BLOCK" )
ck "a missing layer units folder prunes nothing" "[ -L '$U/x.service' ] && [ -L '$U/someone-elses.service' ]"

echo; [ $fail = 0 ] && echo "public units: all passed" || echo "public units: $fail failed"
[ $fail = 0 ]

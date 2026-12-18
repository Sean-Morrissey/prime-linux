#!/usr/bin/env bash
# Exercise wake races without access to a compositor.
set -eu
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp layer/bin/prime-wake "$work/"
export PATH="$work:$PATH" WORK="$work"
cat >"$work/prime-hypr" <<'SH'
#!/bin/bash
echo "$*" >>"$WORK/calls"
[ ! -e "$WORK/offline" ]
SH
cat >"$work/hyprctl" <<'SH'
#!/bin/bash
[ "$*" = "monitors -j" ] || exit 1
case "$(wc -l <"$WORK/calls")" in
    1) echo '[]' ;;
    2) echo '[{"dpmsStatus":true},{"dpmsStatus":false}]' ;;
    3) echo 'invalid' ;;
    *) echo '[{"dpmsStatus":true},{"disabled":true,"dpmsStatus":false}]' ;;
esac
SH
printf '#!/bin/sh\nexit 0\n' >"$work/sleep"
chmod +x "$work/"*
"$work/prime-wake" 2>/dev/null
test "$(wc -l <"$work/calls")" = 4
echo "PASS waits for every enabled output"
: >"$work/calls"; touch "$work/offline"
if "$work/prime-wake" 2>/dev/null; then exit 1; fi
test "$(wc -l <"$work/calls")" = 5
echo "PASS unavailable compositor returns failure after bounded retries"
test "$(sort -u "$work/calls")" = "dispatch dpms on"
echo "PASS only requests display power on"
for file in layer/default/hypr/hypridle.conf layer/bin/prime-idle layer/bin/prime-settings; do
    grep -q 'inhibit_sleep = 3' "$file"
    grep -q 'after_sleep_cmd = .*prime-wake' "$file"
    echo "PASS $file waits for lock and runs the wake helper"
done

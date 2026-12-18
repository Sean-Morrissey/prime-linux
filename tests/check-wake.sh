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

# Replace sysfs in the test copy. Nothing below consults the host GPU, journal
# or running processes.
mkdir -p "$work/card1-Virtual-1/device/device/virtio0"
ln -s /sys/bus/virtio/drivers/virtio_gpu "$work/card1-Virtual-1/device/device/virtio0/driver"
sed -i 's|/sys/class/drm/|"$WORK"/|;s/readlink -f "\${drivers/readlink "\${drivers/' "$work/prime-wake"
cat >"$work/pgrep" <<'SH'
#!/bin/bash
[[ $* == "-u $UID -x hyprlock" && $SCENARIO != unlocked ]]
SH
cat >"$work/journalctl" <<'SH'
#!/bin/bash
[[ $* == *"--since=-10s"* && $* == *"-b -k"* ]] || exit 1
case "$SCENARIO" in
    quiet) exit 0 ;;
    denied) exit 1 ;;
    delayed) if [[ ! -e $WORK/seen ]]; then touch "$WORK/seen"; exit 0; fi ;;
esac
echo 'virtio_gpu response 0x1203'
SH
cat >"$work/prime-hypr" <<'SH'
#!/bin/bash
echo "$*" >>"$WORK/calls"
case "$*" in
    'dispatch dpms on') exit 0 ;;
    'keyword monitor Virtual-1,1440x900,0x0,1')
        echo 1 >"$WORK/mode"
        [[ $SCENARIO != interrupted ]] || exit 124 ;;
    'keyword monitor Virtual-1,1280x800@74.994,0x0,1')
        [[ $SCENARIO != stuck ]] || exit 1
        echo 0 >"$WORK/mode" ;;
    *) exit 1 ;;
esac
SH
cat >"$work/hyprctl" <<'SH'
#!/bin/bash
[[ $* == 'monitors -j' ]] || exit 1
jq -nc --arg scenario "$SCENARIO" --argjson large "$(cat "$WORK/mode")" '
    [{name:"Virtual-1",model:"QEMU Monitor",width:1280,height:800,refreshRate:74.994,
      scale:1,x:0,y:0,transform:0,dpmsStatus:true,availableModes:["1440x900@59.89Hz"]}]
    | if $large == 1 then .[0] += {width:1440,height:900,refreshRate:59.89}
      elif $scenario == "multiple" then . + .
      elif $scenario == "scaled" then .[0].scale = 2
      elif $scenario == "missing" then .[0].availableModes = []
      elif $scenario == "physical" then .[0].name = "DP-1"
      else . end'
SH
chmod +x "$work/"{pgrep,journalctl,prime-hypr,hyprctl}
export SCENARIO
for SCENARIO in physical multiple scaled missing quiet denied unlocked virgl delayed interrupted stuck; do
    : >"$work/calls"
    echo 0 >"$work/mode"
    flags=01001
    [[ $SCENARIO != virgl ]] || flags=11001
    echo "$flags" >"$work/card1-Virtual-1/device/device/virtio0/features"
    result=0
    "$work/prime-wake" 2>"$work/error" || result=$?
    case "$SCENARIO" in
        delayed|interrupted)
            if [[ $SCENARIO == interrupted ]]; then test "$result" = 1; else test "$result" = 0; fi
            test "$(cat "$work/mode")" = 0
            test "$(wc -l <"$work/calls")" = 3
            grep -Fxq 'keyword monitor Virtual-1,1280x800@74.994,0x0,1' "$work/calls" ;;
        virgl)
            test "$result" = 1
            test "$(cat "$work/calls")" = 'dispatch dpms on'
            grep -q '2D VirtIO' "$work/error" ;;
        stuck)
            test "$result" = 1
            test "$(wc -l <"$work/calls")" = 5
            grep -q 'original virtual display mode' "$work/error" ;;
        *)
            test "$result" = 0
            test "$(cat "$work/calls")" = 'dispatch dpms on' ;;
    esac
    echo "PASS VirtIO wake handling ($SCENARIO)"
done

# Reuse the quiet journal case. Only the selected split profile may refresh.
mkdir -p "$work"/{bin,system/login}
cp "$work"/{prime-wake,prime-hypr} "$work/bin/"
sed -i 's|#/sys/class/drm/|#"$WORK"/|' "$work/bin/prime-wake"
cat >"$work/system/login/prime-vm-display" <<'SH'
#!/bin/sh
printf 'AQ_DRM_DEVICES=/dev/dri/card1\nLIBGL_ALWAYS_SOFTWARE=1\n'
SH
chmod +x "$work/system/login/prime-vm-display"
export LIBGL_ALWAYS_SOFTWARE=1 AQ_DRM_DEVICES
for SCENARIO in quiet denied unlocked mismatch; do
    : >"$work/calls"
    echo 0 >"$work/mode"
    AQ_DRM_DEVICES=/dev/dri/card1
    if [[ $SCENARIO == mismatch ]]; then AQ_DRM_DEVICES=/dev/dri/card0; SCENARIO=quiet; fi
    "$work/bin/prime-wake"
    test "$(cat "$work/mode")" = 0
    if [[ $SCENARIO == unlocked || $AQ_DRM_DEVICES != /dev/dri/card1 ]]; then
        test "$(cat "$work/calls")" = 'dispatch dpms on'
    else
        test "$(wc -l <"$work/calls")" = 3
        grep -Fxq 'keyword monitor Virtual-1,1280x800@74.994,0x0,1' "$work/calls"
    fi
    echo "PASS split wake ($SCENARIO, ${AQ_DRM_DEVICES##*/})"
done

#!/usr/bin/env bash
# No real VM or GPU required. Test only software readbacks and fail-closed paths.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME=$work
export XDG_RUNTIME_DIR=$work/runtime XDG_STATE_HOME=$work/state XDG_CONFIG_HOME=$work/config XDG_CACHE_HOME=$work/cache XDG_DATA_HOME=$work/data
mkdir -m700 "$XDG_RUNTIME_DIR"
gcc -Wall -Wextra -Werror tests/vm/virgl-probe.c -o "$work/probe" -lEGL -lGLESv2 -lgbm
printf '\n' | "$work/probe" software --hold > "$work/result"
grep -Fxq 'PASS new context' "$work/result"
echo 'PASS software context reads both colors'
grep -Fxq 'PASS retained context' "$work/result"
echo 'PASS retained software context reads the reverse sequence'
rc=0
"$work/probe" software --hold </dev/null > "$work/result" || rc=$?
test "$rc" = 1 && ! grep -Fq 'PASS retained' "$work/result" || exit 1
echo 'PASS missing wake signal fails'
rc=0
PRIME_VM_RENDER_NODE="$work/missing" "$work/probe" virgl 2>"$work/error" || rc=$?
test "$rc" = 1
grep -Fq 'Cannot open guest render node' "$work/error"
echo 'PASS no implicit software success for missing VirGL'
rc=0
"$work/probe" software --invalid 2>/dev/null || rc=$?
test "$rc" = 2
echo 'PASS bad probe arguments rejected'
printf '#!/bin/sh\necho none\n' > "$work/systemd-detect-virt"
chmod +x "$work/systemd-detect-virt"
if PATH="$work:$PATH" tests/vm/split-virtio.sh touch "$work/run" 2>"$work/error"; then exit 1; fi
grep -Fq 'Requires a KVM guest' "$work/error"
test ! -e "$work/run"
echo 'PASS split display wrapper refuses non-KVM systems'

# Exercise the installed generator using synthetic sysfs and character nodes.
export PATH="$work:$PATH"
mkdir -p "$work"/{sys,dri}
for card in card0 card1; do
    device="$work/sys/$card/device"
    mkdir -p "$device/virtio0" "$device/drm"
    ln -s /sys/bus/virtio/drivers/virtio_gpu "$device/virtio0/driver"
    ln -s /dev/null "$work/dri/$card"
done
mkdir -p "$work/sys/card1-Virtual-1" "$work/sys/card0/device/drm/renderD129"
ln -s /dev/null "$work/dri/renderD129"
echo connected >"$work/sys/card1-Virtual-1/status"
echo 0100 >"$work/sys/card1/device/virtio0/features"
echo 1100 >"$work/sys/card0/device/virtio0/features"
sed -e "s|/sys/class/drm|$work/sys|g;s|/dev/dri|$work/dri|g;s/readlink -f/readlink/" \
    layer/system/login/prime-vm-display >"$work/display"
test -z "$(bash "$work/display")"
echo 'PASS physical session unchanged'
printf '#!/bin/sh\necho kvm\n' > "$work/systemd-detect-virt"
test "$(bash "$work/display")" = "AQ_DRM_DEVICES=$work/dri/card1
LIBGL_ALWAYS_SOFTWARE=1"
echo 'PASS selects the connected 2D console by features'
test "$(bash "$work/display" --render-node)" = "$work/dri/renderD129"
echo 'PASS separate VirGL render node'
mkdir "$work/sys/card2"
test -z "$(bash "$work/display")"
echo 'PASS extra GPU leaves the session alone'
rmdir "$work/sys/card2"
echo disconnected >"$work/sys/card1-Virtual-1/status"
test -z "$(bash "$work/display")"
echo 'PASS disconnected output ignored'
echo connected >"$work/sys/card1-Virtual-1/status"
for flags in 1100 invalid; do
    echo "$flags" >"$work/sys/card1/device/virtio0/features"
    test -z "$(bash "$work/display")"
    echo "PASS refuses ambiguous console features ($flags)"
done

# Keep password prompts usable on a 2D virtio console after suspend.
sed -e "s|/sys/class/drm|$work/sys|g;s|/usr/lib/polkit-kde-authentication-agent-1|$work/kde|g;s/readlink -f/readlink/" \
    layer/bin/prime-auth-agent > "$work/prime-auth-agent"
cp layer/bin/prime-missing-packages "$work/"
cat > "$work/systemctl" <<'SH'
#!/bin/bash
[[ $1 == --user && $2 == start ]] || exit 2
echo "$3"
if [[ $3 == plasma-polkit-agent.service && -e "$HOME/failed" ]]; then exit 1; fi
SH
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' > "$work/pacman"
touch "$work/kde"
chmod +x "$work"/{prime-auth-agent,kde,systemctl,pacman}
agent() { "$work/prime-auth-agent"; }
needed() { bash "$work/prime-missing-packages" os/arch/packages.txt | grep -Fx polkit-kde-agent; }
test "$(agent)" = hyprpolkitagent
echo 'PASS unknown feature bits preserve the original agent'
echo 1100 > "$work/sys/card1/device/virtio0/features"
test "$(agent)" = hyprpolkitagent
echo 'PASS accelerated-only guest keeps Hyprland agent'
echo 0100 > "$work/sys/card1/device/virtio0/features"
test "$(agent)" = plasma-polkit-agent.service
test "$(needed)" = polkit-kde-agent
echo 'PASS 2D guest requests and starts KDE agent'
touch "$work/failed"
test "$(agent)" = $'plasma-polkit-agent.service\nhyprpolkitagent'
echo 'PASS service startup failure falls back to original agent'
chmod -x "$work/kde"
test "$(agent)" = hyprpolkitagent
echo 'PASS missing agent preserves existing prompt provider'
chmod +x "$work/kde"
printf '#!/bin/sh\necho none\n' > "$work/systemd-detect-virt"
test "$(agent)" = hyprpolkitagent
test -z "$(needed || :)"
echo 'PASS physical host keeps its password prompt and package list'

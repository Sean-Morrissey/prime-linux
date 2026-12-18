#!/usr/bin/env bash
# Disposable QEMU guest only. Print the two session assignments for this boot,
# or run a command with the verified 2D console and separate VirGL render node.
set -eu
[[ $(systemd-detect-virt) == kvm ]] || { echo "Requires a KVM guest" >&2; exit 1; }
shopt -s nullglob
cards=(/sys/class/drm/card[0-9]*/device/virtio*/features)
[[ ${#cards[@]} == 2 ]] || { echo "Expected two VirtIO GPUs" >&2; exit 1; }
display= render=
for feature in "${cards[@]}"; do
    [[ $(readlink -f "${feature%/*}/driver") == /sys/bus/virtio/drivers/virtio_gpu ]] || exit 1
    card=${feature#/sys/class/drm/}
    card=${card%%/*}
    [[ $card =~ ^card[0-9]+$ ]] || exit 1
    read -r flags < "$feature"
    case "$flags" in
        0*)
            [[ -z $display && -c /dev/dri/$card && -e /sys/class/drm/$card-Virtual-1 ]] || exit 1
            display=/dev/dri/$card ;;
        1*)
            nodes=(/sys/class/drm/"$card"/device/drm/renderD*)
            [[ -z $render && ${#nodes[@]} == 1 ]] || exit 1
            render=/dev/dri/${nodes[0]##*/}
            [[ -c $render ]] || exit 1 ;;
        *) exit 1 ;;
    esac
done
[[ -n $display && -n $render ]] || exit 1
if (( $# == 0 )); then
    printf 'AQ_DRM_DEVICES=%s\nLIBGL_ALWAYS_SOFTWARE=1\n' "$display"
    exit 0
fi
export AQ_DRM_DEVICES=$display LIBGL_ALWAYS_SOFTWARE=1 PRIME_VM_RENDER_NODE=$render
exec "$@"

#!/usr/bin/env bash
# Run the diagnostic against the same device selection used at login.
set -eu
selector="$(dirname "$(readlink -f "$0")")/../../layer/system/login/prime-vm-display"
[[ $(systemd-detect-virt) == kvm ]] || { echo "Requires a KVM guest" >&2; exit 1; }
settings=$("$selector")
[[ -n $settings ]] || { echo "Expected a split VirtIO display" >&2; exit 1; }
if (( $# == 0 )); then
    printf '%s\n' "$settings"
    exit 0
fi
# shellcheck disable=SC2163  # each line is NAME=value, exported as it is
while IFS= read -r setting; do export "$setting"; done <<<"$settings"
PRIME_VM_RENDER_NODE=$("$selector" --render-node)
[[ -n $PRIME_VM_RENDER_NODE ]] || exit 1
export PRIME_VM_RENDER_NODE
exec "$@"

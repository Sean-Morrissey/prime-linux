#!/usr/bin/env bash
# Phase A recovery rehearsal, isolated: check-desktop-upgrade.sh (signed bad change →
# signed fix restores the tested code; unsigned follow-up refused) in a throwaway
# Arch container, starting from the current signed release. Nothing touches this machine.
#
#   tests/recovery-in-container.sh                       baseline v2026.12.2
#   PRIME_UPGRADE_BASE=v2026.12.1 tests/recovery-in-container.sh
#   PRIME_LEGACY_BASE_REPO=<clone> tests/recovery-in-container.sh
#       also runs the three v2026.10.0 scenarios (desktop-upgrade migrations, the
#       pre-migration backup and restoring it). That release predates the D57
#       history rewrite, so its signed tag is not in this checkout; <clone> is a
#       local clone of the archived history that has it. Only that tag and its
#       history are copied in, and the container checks its signature against
#       this checkout's release key before installing it. Without it those three
#       are reported as SKIP (docs/audits/rc6/recovery-coverage.md).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NAME="prime-recovery-test-$$"; BUNDLE="$(mktemp /tmp/prime-recovery.XXXXXX.bundle)"; LEGACY="$BUNDLE.legacy"
trap 'docker rm -f "$NAME" >/dev/null 2>&1; rm -f "$BUNDLE" "$LEGACY"' EXIT
BASE="prime-test-base:$(sha256sum "$REPO/os/arch/packages.txt" | cut -c1-12)"
docker image inspect "$BASE" >/dev/null 2>&1 || { echo "build $BASE first (tests/install-in-container.sh)"; exit 1; }
if [ -n "${PRIME_LEGACY_BASE_REPO:-}" ]; then
    # only a signed tag object is taken; its signature is checked inside the container
    [ "$(git -C "$PRIME_LEGACY_BASE_REPO" cat-file -t refs/tags/v2026.10.0 2>/dev/null)" = tag ] \
        || { echo "PRIME_LEGACY_BASE_REPO has no annotated v2026.10.0 tag"; exit 1; }
    git -C "$PRIME_LEGACY_BASE_REPO" bundle create "$LEGACY" refs/tags/v2026.10.0 >/dev/null 2>&1
fi
docker run -d --name "$NAME" "$BASE" sleep infinity >/dev/null
docker exec "$NAME" useradd -m alex
git -C "$REPO" bundle create "$BUNDLE" --all >/dev/null 2>&1      # the release tags too
docker cp "$BUNDLE" "$NAME":/tmp/prime.bundle
docker exec -u alex "$NAME" git clone -q /tmp/prime.bundle /home/alex/src
docker exec -u alex "$NAME" git -C /home/alex/src checkout -q "$(git -C "$REPO" rev-parse HEAD)"
docker cp "$REPO/." "$NAME":/home/alex/src-worktree                # uncommitted changes too
docker exec "$NAME" bash -c 'rm -rf /home/alex/src-worktree/.git && cp -a /home/alex/src-worktree/. /home/alex/src/ && chown -R alex: /home/alex/src'
docker exec -u alex "$NAME" bash -c 'cd ~/src && git add -A && git -c user.name=t -c user.email=t@t commit -qm wip || true'
rehearse() { # rehearse BASELINE
    echo "== recovery rehearsal from $1"
    docker exec -u alex -e HOME=/home/alex -e "PRIME_UPGRADE_BASE=$1" "$NAME" \
        bash -c 'cd ~/src && timeout 600 bash tests/check-desktop-upgrade.sh'
}
rehearse "${PRIME_UPGRADE_BASE:-v2026.12.2}"
if [ -s "$LEGACY" ]; then
    docker cp "$LEGACY" "$NAME":/tmp/legacy.bundle
    docker exec -u alex "$NAME" git -C /home/alex/src fetch -q /tmp/legacy.bundle refs/tags/v2026.10.0:refs/tags/v2026.10.0
    rehearse v2026.10.0
else
    echo "== recovery rehearsal from v2026.10.0"
    for s in "layout, Hyprland 0.57 and window-rule migrations" "pre-migration backup and single recovery point" \
             "restoring the pre-migration settings copy"; do
        echo "SKIP  $s (needs the signed v2026.10.0 baseline, which the D57 rewrite removed from this history; set PRIME_LEGACY_BASE_REPO to a clone of the archived history, see docs/audits/rc6/recovery-coverage.md)"
    done
fi

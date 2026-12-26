#!/usr/bin/env bash
# Phase A recovery rehearsal, isolated: check-desktop-upgrade.sh (signed bad change →
# signed fix restores the tested code; unsigned follow-up refused) in a throwaway
# Arch container, starting from the current signed release. Nothing touches this machine.
#
#   tests/recovery-in-container.sh                       baseline v2026.12.2
#   PRIME_UPGRADE_BASE=v2026.12.1 tests/recovery-in-container.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NAME="prime-recovery-test-$$"; BUNDLE="$(mktemp /tmp/prime-recovery.XXXXXX.bundle)"
trap 'docker rm -f "$NAME" >/dev/null 2>&1; rm -f "$BUNDLE"' EXIT
BASE="prime-test-base:$(sha256sum "$REPO/os/arch/packages.txt" | cut -c1-12)"
docker image inspect "$BASE" >/dev/null 2>&1 || { echo "build $BASE first (tests/install-in-container.sh)"; exit 1; }
docker run -d --name "$NAME" "$BASE" sleep infinity >/dev/null
docker exec "$NAME" useradd -m alex
git -C "$REPO" bundle create "$BUNDLE" --all >/dev/null 2>&1      # the release tags too
docker cp "$BUNDLE" "$NAME":/tmp/prime.bundle
docker exec -u alex "$NAME" git clone -q /tmp/prime.bundle /home/alex/src
docker exec -u alex "$NAME" git -C /home/alex/src checkout -q "$(git -C "$REPO" rev-parse HEAD)"
docker cp "$REPO/." "$NAME":/home/alex/src-worktree                # uncommitted changes too
docker exec "$NAME" bash -c 'rm -rf /home/alex/src-worktree/.git && cp -a /home/alex/src-worktree/. /home/alex/src/ && chown -R alex: /home/alex/src'
docker exec -u alex "$NAME" bash -c 'cd ~/src && git add -A && git -c user.name=t -c user.email=t@t commit -qm wip || true'
docker exec -u alex -e HOME=/home/alex -e "PRIME_UPGRADE_BASE=${PRIME_UPGRADE_BASE:-v2026.12.2}" "$NAME" \
    bash -c 'cd ~/src && timeout 600 bash tests/check-desktop-upgrade.sh'

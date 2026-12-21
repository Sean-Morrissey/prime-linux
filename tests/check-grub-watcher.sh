#!/usr/bin/env bash
# tests/check-grub-watcher.sh — the system installer switches GRUB's snapshot
# watcher (grub-btrfsd) on only when it can work and Prime is the one introducing
# it: a first install with the unit, inotifywait, GRUB and a btrfs root with
# snapshots. A watcher switched off or masked on a computer Prime is already on is
# left as it is, and every skip says why in one line. The installer's own function
# runs against stand-in commands and a fake root: nothing on this computer changes.
#   bash tests/check-grub-watcher.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -8; fail=$((fail+1)); fi; }
IS="$L/system/install-system.sh"

# the installer's say() and review_grub_btrfsd(), exactly as shipped
{ sed -n '/^say() {/p' "$IS"; sed -n '/^review_grub_btrfsd() {/,/^}/p' "$IS"; } > "$T/fn.sh"
ck "the installer has the watcher review" "grep -q '^review_grub_btrfsd()' '$T/fn.sh'"
ck "the installer calls it with the first-install flag, never enables the watcher elsewhere" \
   "grep -q 'review_grub_btrfsd \"\$fresh\"' '$IS' && [ \$(grep -c 'enable --now grub-btrfsd' '$IS') = 1 ]"

mkdir -p "$T/fake" "$T/sys"
for t in bash env grep sed cat mkdir touch rm printf; do p="$(command -v "$t")" && ln -sf "$p" "$T/sys/$t"; done
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$T/fake/$1"; chmod +x "$T/fake/$1"; }
fake pacman 'echo "pacman $*" >> "$LOG"; [ "$*" = "-Qq grub-btrfs" ] && [ -e "$STATE/grub-btrfs" ]'
fake findmnt 'cat "$STATE/fstype" 2>/dev/null'
fake systemctl 'echo "systemctl $*" >> "$LOG"; case "$*" in
  "is-enabled grub-btrfsd.service") if [ -e "$STATE/unit" ]; then cat "$STATE/unit"; [ "$(cat "$STATE/unit")" = enabled ]; else echo not-found; exit 1; fi ;;
  "enable --now grub-btrfsd.service") echo enabled > "$STATE/unit" ;;
  *) exit 1 ;; esac'
fake inotifywait-real 'exit 0'

# scenario: a fresh computer with everything present; flags then knock one piece out
setup() {
  rm -rf "${T:?}/root" "$T/state" "$T/log" "$T/fake/inotifywait"; mkdir -p "$T/root/boot/grub" "$T/root/etc/snapper/configs" "$T/state"
  : > "$T/root/etc/snapper/configs/root"; : > "$T/state/grub-btrfs"; echo btrfs > "$T/state/fstype"
  echo disabled > "$T/state/unit"; cp "$T/fake/inotifywait-real" "$T/fake/inotifywait"; : > "$T/log"
}
review() { # review FRESH → output in $T/said
  env -i PATH="$T/fake:$T/sys" LOG="$T/log" STATE="$T/state" SYS="$T/root" \
    bash -c ". '$T/fn.sh'; review_grub_btrfsd $1" > "$T/said" 2>&1 </dev/null
}
enabled() { grep -qx 'systemctl enable --now grub-btrfsd.service' "$T/log"; }
oneline() { [ "$(grep -c . "$T/said")" = 1 ] && grep -q "^    GRUB snapshot watcher: $1" "$T/said"; }

setup; review 1
ck "fresh install, everything present: switched on, says so" "enabled && oneline 'on '"
setup; rm "$T/fake/inotifywait"; review 1
ck "fresh install without inotifywait: not switched on, names inotify-tools" "! enabled && oneline 'not switched on.*inotify-tools'"
setup; review 0
ck "already on Prime and switched off: left off, says why" "! enabled && oneline 'left off' && grep -qx disabled '$T/state/unit'"
setup; rm "$T/fake/inotifywait"; review 0
ck "already on Prime, switched off, inotifywait missing: still left off" "! enabled && oneline 'left off'"
setup; echo masked > "$T/state/unit"; review 1
ck "masked, even on a first install: left masked, says so" "! enabled && oneline 'left masked'"
setup; echo enabled > "$T/state/unit"; review 0
ck "already on: nothing to do, nothing said" "! enabled && [ ! -s '$T/said' ]"
setup; rm -f "$T/state/unit"; review 1
ck "no grub-btrfsd unit: skipped, says it isn't installed" "! enabled && oneline 'skipped.*not installed'"
setup; rm -rf "$T/root/boot/grub"; review 1
ck "no GRUB install: skipped, says so" "! enabled && oneline 'skipped.*GRUB is not installed'"
setup; echo ext4 > "$T/state/fstype"; review 1
ck "root disk not btrfs: skipped, says so" "! enabled && oneline 'skipped.*not btrfs'"
setup; rm "$T/root/etc/snapper/configs/root"; review 1
ck "no system snapshots: skipped, says so" "! enabled && oneline 'skipped.*snapshots are not set up'"
setup; rm "$T/state/grub-btrfs"; review 1
ck "grub-btrfs not installed (another boot menu): untouched and quiet" "! enabled && [ ! -s '$T/said' ] && ! grep -q '^systemctl' '$T/log'"

# the repair button installs what the watcher needs before switching it on
ck "Check and fix's boot-menu repair installs inotify-tools with grub-btrfs" \
   "grep -q 'pacman -S --needed --noconfirm grub-btrfs inotify-tools && systemctl enable --now grub-btrfsd.service' '$L/bin/prime-fix'"
ck "the health check reports a watcher that is on without inotifywait" \
   "sed -n '/^    grub)/,/;;/p' '$L/system/updates/prime-system-update' | grep -q 'command -v inotifywait'"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

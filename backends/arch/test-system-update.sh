#!/usr/bin/env bash
# Sandbox tests for Prime's real updater (layer/system/updates/prime-system-update),
# its installer (layer/system/install-system.sh), the update-policy CLI and the
# pacman backup hook. Nothing here needs root or touches this machine: every
# command that could change a system (pacman, snapper, systemctl, flatpak,
# runuser…) is a fake on PATH — and the updater itself refuses to run in test
# mode if any of them would resolve to the real one.
#
# Run: bash backends/arch/test-system-update.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAYER="$(cd "$HERE/../../layer" && pwd)"
ENGINE="$LAYER/system/updates/prime-system-update"
T="$(mktemp -d "${TMPDIR:-/tmp}/prime-sysupd-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
c_ok=$'\033[32m'; c_bad=$'\033[31m'; c_b=$'\033[1m'; c_r=$'\033[0m'
section() { printf '\n%s%s%s\n' "$c_b" "$*" "$c_r"; }
good() { printf '  %s✓%s %s\n' "$c_ok" "$c_r" "$*"; pass=$((pass+1)); }
nope() { printf '  %s✗%s %s\n' "$c_bad" "$c_r" "$*"; fail=$((fail+1)); }
check() { if [ "$2" = "$3" ]; then good "$1"; else nope "$1 (expected '$2', got '$3')"; fi; }
has()   { if grep -q -- "$2" "$3" 2>/dev/null; then good "$1"; else nope "$1 (no '$2' in $(basename "$3"))"; fi; }
hasnt() { if grep -q -- "$2" "$3" 2>/dev/null; then nope "$1 (found '$2')"; else good "$1"; fi; }

# ── fake commands ────────────────────────────────────────────────────────────
FB="$T/fakebin"; mkdir -p "$FB"
fake() { printf '#!/usr/bin/env bash\necho "%s $*" >> "$FAKE/calls"\n%s\n' "$1" "${2:-exit 0}" > "$FB/$1"; chmod +x "$FB/$1"; }
cat > "$FB/pacman" <<'EOF'
#!/usr/bin/env bash
echo "pacman $*" >> "$FAKE/calls"
case "$1" in
  -Sy|-Syy) [ -e "$FAKE/fail_sync" ] && { echo "error: failed retrieving file 'core.db'"; exit 1; }; exit 0 ;;
  -Qu)  [ ! -e "$FAKE/query_error" ] || { echo "cannot read database" >&2; exit 1; }
        [ -s "$FAKE/pending" ] || exit 1
        cat "$FAKE/pending"; exit 0 ;;
  -Suw) [ -e "$FAKE/fail_download" ] && { echo "error: failed retrieving file 'x.pkg.tar.zst' : Operation too slow"; exit 1; }; exit 0 ;;
  -Su)
    if [ -e "$FAKE/fail_install" ]; then
      [ -e "$FAKE/partial" ] && { echo half >> "$FAKE/installed"; rm -f "$FAKE/fail_install"; }
      echo "error: failed to commit transaction"; exit 1
    fi
    if [ -s "$FAKE/remove" ]; then
      mv "$PRIME_BOOT_DIR/$(cat "$FAKE/remove")" "$FAKE/removed" || exit 1
    fi
    if [ -e "$FAKE/lose-initrd" ]; then
      : > "$PRIME_BOOT_DIR/initramfs-linux-cachyos.img"
    fi
    ts="$(date '+%Y-%m-%dT%H:%M:%S%z')"
    while read -r p v; do echo "[$ts] [ALPM] upgraded $p ($v -> 2)" >> "$FAKE/pacman.log"; done < "$FAKE/pending"
    : > "$FAKE/pending"; echo upgraded >> "$FAKE/installed"; exit 0 ;;
  -S)   exit 0 ;;
  -Q)   cat "$FAKE/installed"; exit 0 ;;
  -Qq)  if [ "$#" = 1 ]; then cat "$FAKE/installed"; exit; fi
        grep -qx "$2" "$FAKE/pkgs" 2>/dev/null; exit ;;
  -Qnq) cat "$FAKE/installed"; exit ;;
  -Qqg) exit 1 ;;
  -Dk)  exit 0 ;;
esac
exit 0
EOF
chmod +x "$FB/pacman"
fake pacman-conf 'case "$1" in
  --repo-list) printf "core\ncachyos\n" ;;
  SigLevel) printf "PackageRequired\nPackageTrustedOnly\nDatabaseOptional\n" ;;
  -r) if [ "$2" = cachyos ] && [ -f "$FAKE/policy" ]; then cat "$FAKE/policy"; fi ;;
esac'
fake snapper 'if [ "${3:-}" = --jsonout ]; then cat "$FAKE/saved.json"; exit; fi
[ ! -e "$FAKE/fail_snap" ] || exit 1; if [ -e "$FAKE/bad_snap" ]; then echo invalid; else echo 42; fi'
fake systemctl '[ "${1:-}" = --failed ] && { cat "$FAKE/failed" 2>/dev/null; exit 0; }; exit 1'
fake runuser 'shift 3; exec "$@"'
fake paru 'cat "$FAKE/aur" 2>/dev/null'
for c in flatpak systemd-run systemd-inhibit mkinitcpio limine-mkinitcpio dracut cachyos-rate-mirrors reflector; do fake "$c"; done

# prime-recovery's verified copy: only a computer with $FAKE/capture has one.
cat > "$T/fake-recovery" <<'EOF'
#!/usr/bin/env bash
echo "recovery $*" >> "$FAKE/calls"
[ "$1" = capture ] && [ -e "$FAKE/capture" ] || { echo "Recovery stopped: simulated" >&2; exit 3; }
printf '%064d\n' 7
EOF
chmod +x "$T/fake-recovery"

NOW=1790000000
world() { # world <name> — a fresh fake computer, updates waiting
  W="$T/$1"; FAKE="$W/fake"; mkdir -p "$FAKE" "$W/state" "$W/home" "$W/boot" "$W/modules/7.0-cachyos"
  printf 'archlinux-keyring 1\nlinux-cachyos 7.0\nfirefox 140\n' > "$FAKE/pending"
  printf 'base 1\n' > "$FAKE/installed"; printf 'snap-pac\nlimine-snapper-sync\n' > "$FAKE/pkgs"; : > "$FAKE/pacman.log"
  echo linux-cachyos > "$W/modules/7.0-cachyos/pkgbase"
  mkdir -p "$W/boot/EFI/BOOT"
  echo loader > "$W/boot/EFI/BOOT/BOOTX64.EFI"
  echo config > "$W/boot/limine.conf"
  echo k > "$W/boot/vmlinuz-linux-cachyos"; echo i > "$W/boot/initramfs-linux-cachyos.img"
  cp "$LAYER/system/updates/updates.conf" "$W/updates.conf"
  echo $((NOW - 3 * 86400)) > "$W/state/installed-at"
  facts "away_minutes=60" "gaming=-" "power=ac" "metered=no" "free_gb=50" "boot_free_mb=-" "pkg_busy=-" \
        "root_fs=btrfs" "snapper_root=yes" "bootloader=limine" "repo_updates=3" "flatpak_updates=0" \
        "aur_updates=0" "security_updates=0" "sessions=-"
  HOUR=4
}
facts() { printf '%s\n' "$@" > "$W/facts"; }
fact()  { echo "$1" >> "$W/facts"; }        # later lines win
eng() { # eng <args…>  → output in $W/out, exit code in $rc
  env HOME="$W/home" PRIME_TEST_ALLOW_NONROOT=1 PRIME_ALLOW_REAL_SYSTEM_CHANGES="${ALLOW:-yes}" PATH="$FB:$PATH" FAKE="$FAKE" \
    PRIME_UPDATES_CONF="$W/updates.conf" PRIME_UPDATES_STATE="$W/state" PRIME_FACTS_FILE="$W/facts" \
    PRIME_PACMAN_LOCK="$W/db.lck" PRIME_PACMAN_LOG="$FAKE/pacman.log" PRIME_BOOT_DIR="$W/boot" PRIME_MODULES_DIR="$W/modules" \
    PRIME_RECOVERY_HELPER="$T/fake-recovery" PRIME_NOW_EPOCH="$NOW" PRIME_NOW_HOUR="$HOUR" "$ENGINE" "$@" > "$W/out" 2>&1
  rc=$?
}
installed() { cat "$FAKE/calls" 2>/dev/null | grep -c 'pacman -Su --needed' || true; }
status_of() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$W/state/last-run.json" 2>/dev/null; }

section "1. idle maths (the old supervisor mixed microseconds and seconds)"
src="$(sed -n '/^idle_minutes_from()/,/^}/p' "$ENGINE")"; eval "$src"
check "10 minutes idle reads as 10" 10 "$(idle_minutes_from 1000.5 $(( (1000500000 - 600000000) )))"
check "idle-since in the future reads as 0" 0 "$(idle_minutes_from 100 200000000)"
check "2 hours idle on a machine up 30 days" 120 "$(idle_minutes_from 2592000 $(( (2592000 - 7200) * 1000000 )))"

section "2. update hours, nobody at the computer → installs, snapshot first, keyring first"
world night; eng cycle
check "cycle exits cleanly" 0 "$rc"
check "packages installed once" 1 "$(installed)"
order="$(grep -oE 'pacman -Sy |pacman -S --needed|pacman -Suw|snapper -c|pacman -Su --needed' "$FAKE/calls" | tr '\n' ',' )"
check "order: snapshot, sync, keyring, download, install" "snapper -c,pacman -Sy ,pacman -S --needed,pacman -Suw,pacman -Su --needed," "$order"
has "keyring packages updated on their own first" "pacman -S --needed .*archlinux-keyring" "$FAKE/calls"
check "result recorded" ok "$(status_of)"
has "restart advised (new kernel)" '"restart": "yes"' "$W/state/last-run.json"
has "snapshot number recorded" '"snapshot": "42"' "$W/state/last-run.json"
has "pop-up held for quiet hours (4am)" "held for quiet hours" "$W/state/history.log"
eng cycle
check "second run the same night does nothing (once a day)" 1 "$(installed)"

echo '{"root":[{"number":42,"type":"single","description":"Prime: before update 2026-12-16 10:30"}]}' > "$FAKE/saved.json"
echo kernel > "$W/modules/7.0-cachyos/vmlinuz"
cp -R "$W/modules" "$W/state/test-saved-modules"
eng verify-recovery 42
check "unchanged startup files allow review" 0 "$rc"
has "verified snapshot time" "2026-12-16 10:30" "$W/out"
mkdir "$W/modules/6.18.68-lts" "$W/state/test-saved-modules/6.18.67-lts"
echo lts-current > "$W/modules/6.18.68-lts/vmlinuz"
echo lts-saved > "$W/state/test-saved-modules/6.18.67-lts/vmlinuz"
eng review-recovery 42
check "changed secondary kernel still refuses review" 3 "$rc"
check "review explains secondary kernel mismatch" kernel-mismatch "$(cat "$W/out")"
eng stage-recovery 42
check "secondary kernel mismatch blocks staging" 3 "$rc"
hasnt "stage emits no review token" kernel-mismatch "$W/out"
mv "$W/modules/6.18.68-lts" "$W/current-lts"
mv "$W/state/test-saved-modules/6.18.67-lts" "$W/saved-lts"
echo other > "$W/modules/7.0-cachyos/vmlinuz"
eng verify-recovery 42
check "different kernel image blocks restore" 3 "$rc"
echo kernel > "$W/modules/7.0-cachyos/vmlinuz"
mv "$W/modules/7.0-cachyos" "$W/modules/6"
eng verify-recovery 42
check "different kernel version blocks restore" 3 "$rc"
mv "$W/modules/6" "$W/modules/7.0-cachyos"
mv "$W/modules/7.0-cachyos/vmlinuz" "$W/img"
eng verify-recovery 42
check "empty kernel inventory blocks restore" 3 "$rc"
eng review-recovery 42
check "missing kernel inventory blocks review" 3 "$rc"
hasnt "no mismatch diagnosis for missing kernel inventory" kernel-mismatch "$W/out"
mv "$W/img" "$W/modules/7.0-cachyos/vmlinuz"
sed -i 's/before update/other/' "$FAKE/saved.json"
eng verify-recovery 42
check "other snapshot descriptions blocked" 3 "$rc"
sed -i 's/other/before update/' "$FAKE/saved.json"
eng verify-recovery 43
check "unrelated snapshot cannot borrow a boot record" 3 "$rc"
for img in EFI/BOOT/BOOTX64.EFI limine.conf vmlinuz-linux-cachyos initramfs-linux-cachyos.img; do
  mv "$W/boot/$img" "$W/original"
  echo changed > "$W/boot/$img"
  eng verify-recovery 42
  check "changed $img blocks recovery" 3 "$rc"
  mv "$W/original" "$W/boot/$img"
done
mv "$W/boot/EFI" "$W/efi-hidden"
eng verify-recovery 42
check "missing EFI blocks recovery" 3 "$rc"
mv "$W/efi-hidden" "$W/boot/EFI"
touch "$W/db.lck"
eng verify-recovery 42
check "package transaction blocks recovery" 3 "$rc"
rm "$W/db.lck"
mv "$W/state/snapshot-boot" "$W/previous"
eng verify-recovery 42
check "old snapshot without boot checks blocks recovery" 3 "$rc"

world libinput
echo 'libinput 1.33.0' > "$FAKE/pending"
eng cycle
has "running compositor still holds old libinput until a new session" '"restart": "soon"' "$W/state/last-run.json"
hasnt "input driver refresh never reboots automatically" "systemctl reboot" "$FAKE/calls"

for scenario in unsupported disabled fail_snap bad_snap; do
  world "$scenario"
  case "$scenario" in
    unsupported) fact root_fs=ext4 ;;
    disabled) sed -i 's/^SNAPSHOTS=.*/SNAPSHOTS=off/' "$W/updates.conf" ;;
    *) touch "$FAKE/$scenario" ;;
  esac
  eng cycle
  check "$scenario stops nightly updates" failed "$(status_of)"
  hasnt "$scenario blocks even sync and signing keys" "pacman -S" "$FAKE/calls"
done
world manual_nosnap; fact root_fs=ext4; eng apply --manual
check "manual auto policy still supports other filesystems" 1 "$(installed)"

for weak in PackageOptional PackageTrustAll; do
  world "$weak"
  printf '%s\n' "$weak" > "$FAKE/policy"
  eng cycle
  check "$weak blocks automatic updates" failed "$(status_of)"
  hasnt "package trust checked before refresh" 'pacman -S' "$FAKE/calls"
  eng apply --manual
  check "$weak blocks manual installation" 1 "$rc"
done

world trial-pause
touch "$W/state/recovery-trial"
eng status --json
check "trial pause visible to Settings" true "$(jq -r .paused "$W/out")"
eng gates
has "gates explain the trial" "finish recovery" "$W/out"
eng cycle
check "the timer waits for a trial decision" 2 "$rc"
eng apply --manual
check "manual system updates wait for a trial decision" 2 "$rc"
check "the trial runs no package transaction" 0 "$(installed)"
eng stage-recovery 0
check "zero cannot select a recovery snapshot" 3 "$rc"

section "3. update hours but someone is using the computer → waits"
world busy; fact away_minutes=2; eng cycle
check "nothing installed" 0 "$(installed)"
has "says why" "someone is using the computer" "$W/out"

world locking
sed -i '/^away_minutes=/d' "$W/facts"
fact "sessions=1 1000 test"
fake pgrep 'exit 0'
fake loginctl 'case "$1:${4:-}" in
  list-sessions:*) printf "1\n2\n" ;;
  *:Type) echo wayland ;;
  *:Active) echo yes ;;
  *:User) echo 1000 ;;
  *:Name) echo test ;;
  *:LockedHint) [ -f "$FAKE/locked-$2" ] && echo yes || echo no ;;
  *) echo no ;;
esac'
eng cycle
check "a running locker alone never marks a session locked" 0 "$(installed)"
touch "$FAKE/locked-1"
eng cycle
check "a compositor-confirmed lock permits an overnight update" 1 "$(installed)"
world second-session
sed -i '/^away_minutes=/d; /^sessions=/d' "$W/facts"
touch "$FAKE/locked-2"
eng cycle
check "a second session's lock leaves the active session alone" 0 "$(installed)"
rm -f "$FB/pgrep" "$FB/loginctl"

section "4. outside update hours, not overdue → waits"
world day; HOUR=14; echo $((NOW - 3600)) > "$W/state/installed-at"; eng cycle
check "nothing installed" 0 "$(installed)"

section "5. computer is off every night → catches up when overdue and nobody is using it"
world offnights; HOUR=14; eng cycle
check "installed (3 days overdue, away)" 1 "$(installed)"
world offnights2; HOUR=14; fact away_minutes=0; eng cycle
check "…but not while someone is working" 0 "$(installed)"

section "6. never during a game, on low battery, on a metered connection"
world game; fact "gaming=gamescope fullscreen"; eng cycle
check "game running: nothing installed" 0 "$(installed)"; has "says so" "game or fullscreen" "$W/out"
world batt; fact "power=battery 30"; eng cycle
check "battery 30%: nothing installed" 0 "$(installed)"; has "says so" "on battery at 30%" "$W/out"
world batt2; fact "power=battery 80"; eng cycle
check "battery 80%: installs" 1 "$(installed)"
world metered; fact metered=yes; eng cycle
check "metered: nothing installed" 0 "$(installed)"

section "7. policies"
world off; sed -i 's/^POLICY=.*/POLICY=off/' "$W/updates.conf"; eng cycle
check "off: nothing at all" 0 "$(installed)"; hasnt "off: doesn't even check" "pacman" "$FAKE/calls"
world ask; sed -i 's/^POLICY=.*/POLICY=ask/' "$W/updates.conf"; HOUR=14; eng cycle
check "ask: nothing installed" 0 "$(installed)"
has "ask: offers Install now" "Install now" "$W/state/notifications.test"
world sec0; sed -i 's/^POLICY=.*/POLICY=security/' "$W/updates.conf"; echo $((NOW - 86400)) > "$W/state/last-success"; echo 0 > "$W/state/last-attempt"; eng cycle
check "security, no security fix waiting: waits" 0 "$(installed)"
world sec2; sed -i 's/^POLICY=.*/POLICY=security/' "$W/updates.conf"; fact security_updates=2; eng cycle
check "security, 2 security fixes waiting: full update" 1 "$(installed)"
world sec-old; sed -i 's/^POLICY=.*/POLICY=security/' "$W/updates.conf"; echo $((NOW - 40 * 86400)) > "$W/state/last-success"; eng cycle
check "security, 40 days since the last update: full update anyway" 1 "$(installed)"

section "8. a download fails → no full upgrade, mirrors refreshed, retried later"
world dl; touch "$FAKE/fail_download"; eng cycle
check "nothing installed" 0 "$(installed)"
has "signing key changes have a snapshot" "snapper" "$FAKE/calls"
has "faster mirrors picked" "cachyos-rate-mirrors" "$FAKE/calls"
check "result: skipped (download incomplete)" skipped "$(status_of)"
check "not counted as a failure" "" "$(cat "$W/state/failcount" 2>/dev/null)"

section "9. install fails before changing anything → failure counted; stops after FAIL_LIMIT"
world inst; touch "$FAKE/fail_install"; eng cycle
check "result: failed" failed "$(status_of)"; check "failure count 1" 1 "$(cat "$W/state/failcount")"
has "accounts for signing key changes" "Signing keys may already have changed" "$W/state/last-run.json"
echo 0 > "$W/state/last-attempt"; eng cycle; check "failure count 2" 2 "$(cat "$W/state/failcount")"
echo 0 > "$W/state/last-attempt"; : > "$FAKE/calls"; eng cycle
has "third night: stops and waits for a person" "waiting for a person" "$W/out"
hasnt "…without touching pacman" "pacman" "$FAKE/calls"

section "10. install stops part-way → finishes it (never left half-updated)"
world partial; touch "$FAKE/fail_install" "$FAKE/partial"; eng cycle
check "retried and finished" ok "$(status_of)"
check "install attempted twice" 2 "$(installed)"

section "11. after the update: missing startup image is rebuilt"
fake mkinitcpio 'case "$(cat "$FAKE/repair" 2>/dev/null)" in
  fail) exit 1 ;;
  empty) exit 0 ;;
  *) echo rebuilt > "$PRIME_BOOT_DIR/initramfs-linux-cachyos.img" ;;
esac'
world missing_startup
rm "$W/boot/initramfs-linux-cachyos.img"
eng cycle
check "no startup evidence blocks unattended installs" failed "$(status_of)"
hasnt "startup check precedes sync and keyring" "pacman -S" "$FAKE/calls"
eng apply --manual
has "manual repair can rebuild missing image" "mkinitcpio -P" "$FAKE/calls"
has "no graphical restore for unverified startup" "42 unavailable" "$W/state/snapshot-boot"

world initrd; touch "$FAKE/lose-initrd"; eng cycle
has "mkinitcpio -P run" "mkinitcpio -P" "$FAKE/calls"
check "machine reported fine after the repair" ok "$(status_of)"

for repair in fail empty; do
  world "repair-$repair"
  echo "$repair" > "$FAKE/repair"
  touch "$FAKE/lose-initrd"
  eng cycle
  check "$repair rebuild fails the service" 5 "$rc"
  check "$repair rebuild requires recovery" broken "$(status_of)"
  has "no restart recommendation" '"restart": "no"' "$W/state/last-run.json"
  has "recovery message despite quiet hours" 'NOTIFY\[critical\].*#42' "$W/state/notifications.test"
  echo 0 > "$W/state/last-attempt"; : > "$FAKE/calls"
  eng cycle
  hasnt "unattended retry cannot replace the restore point" "pacman -S" "$FAKE/calls"
  eng undo
  has "recovery points to the original snapshot" '#42' "$W/out"
  hasnt "no blind restart after failed repair" '1. Restart' "$W/out"
  rm "$FAKE/lose-initrd"
  echo fixed > "$FAKE/repair"
  eng apply --manual
  check "manual repair verifies the rebuilt image" ok "$(status_of)"
  echo 0 > "$W/state/last-attempt"; : > "$FAKE/calls"
  eng cycle
  has "automatic updates resume after repair" 'pacman -Sy' "$FAKE/calls"
done

section "11a. A silent startup failure must never recommend a restart"
for item in vmlinuz-linux-cachyos EFI/BOOT/BOOTX64.EFI EFI/Linux/cachyos.efi limine.conf; do
  world "missing-${item##*/}"
  mkdir -p "$W/boot/EFI/Linux"
  echo unified > "$W/boot/EFI/Linux/cachyos.efi"
  echo limine-mkinitcpio-hook >> "$FAKE/pkgs"
  echo "$item" > "$FAKE/remove"
  echo empty > "$FAKE/repair"
  eng cycle
  check "injected loss of $item" yes "$([ -s "$FAKE/removed" ] && echo yes)"
  check "$item failure blocks reboot" broken "$(status_of)"
  check "$item restart advice" no "$(jq -r .restart "$W/state/last-run.json")"
  check "$item pauses automation" 42 "$(cat "$W/state/recovery-required" 2>/dev/null)"
  eng apply --manual
  check "still missing $item after retry" broken "$(status_of)"
  mv "$FAKE/removed" "$W/boot/$item"
  eng apply --manual
  check "restored $item permits recovery" ok "$(status_of)"
done
world timeout
sed -i -E '/^(flatpak_updates|repo_updates|aur_updates)=/d' "$W/facts"
fake checkupdates 'exit 124'
fake flatpak 'exit 124'
echo '7 2 1' > "$W/state/pending"
eng cycle
check "no success stamp for timeouts" no "$([ -e "$W/state/last-success" ] && echo yes || echo no)"
check "last known counts retained" "7 2 1" "$(cat "$W/state/pending")"
eng check
has "failed queries are visible" "unavailable" "$W/out"
fake checkupdates 'exit 2'
fake flatpak 'exit 0'
NOW=$((NOW+3601))
eng cycle
check "no updates is a valid retry" "$NOW" "$(cat "$W/state/last-success" 2>/dev/null)"
NOW=$((NOW-3601))

world empty-community
sed -i '/^aur_updates=/d' "$W/facts"
echo "MAIN_USER=$(id -un)" >> "$W/updates.conf"
fake paru 'exit 1'
eng check
has "confirmed native-only system has zero community updates" "Community: 0" "$W/out"
fake paru 'echo failed >&2; exit 1'
eng check
has "community diagnostic remains visible even on native-only systems" "Community: unavailable" "$W/out"
fake paru 'cat "$FAKE/aur" 2>/dev/null'

world app-outage
echo "3 2 1" > "$W/state/pending"
sed -i '/^flatpak_updates=/d' "$W/facts"
fake flatpak 'exit 124'
eng cycle
check "official updates still install during app outage" 1 "$(installed)"
check "stale pre-install counts retired" no "$([ -f "$W/state/pending" ] && echo yes || echo no)"
check "app outage remains visible" attention "$(status_of)"
echo 27 > "$W/state/recovery-required"
eng status --json
has "status exposes the restore target, not the latest snapshot" '"recovery_snapshot": "27"' "$W/out"
eng apply --manual
check "app outage does not trap a healthy boot in repair" no "$([ -e "$W/state/recovery-required" ] && echo yes || echo no)"
fake flatpak 'exit 0'
eng apply --manual
check "successful manual retry clears failed check" no "$([ -e "$W/state/check-failed" ] && echo yes || echo no)"

world manual-broken
echo fail > "$FAKE/repair"
: > "$W/boot/initramfs-linux-cachyos.img"
eng apply --manual
check "manual broken update fails" 1 "$rc"
has "manual broken result" 'RESULT broken' "$W/out"
hasnt "no restart suggestion after failed repair" 'restart when convenient' "$W/out"

section "11b. recovery guidance follows the original package transaction"
eng status --json
check "status reports automatic pause" true "$(jq -r .paused "$W/out")"
PRIME_UPDATES_STATE="$W/state" "$LAYER/bin/prime-updates-settings" --status-line > "$W/out"
has "Settings warns before a restart" "Do not restart" "$W/out"
eng apply
check "nonmanual apply blocked during recovery" 1 "$rc"
echo 83 > "$W/state/snapshot-last"
eng undo
has "another attempt cannot hide the recovery reference" "#42" "$W/out"
hasnt "ignore a newer snapshot during recovery" "#83" "$W/out"

touch "$FAKE/query_error"
eng apply --manual
check "a query error fails repair" 1 "$rc"
check "query error leaves recovery paused" 42 "$(cat "$W/state/recovery-required")"
hasnt "service must not treat a broken update as success" '^SuccessExitStatus=.*5' "$LAYER/system/updates/prime-system-update.service"

world empty-check
echo 27 > "$W/state/snapshot-last"
: > "$FAKE/pending"
eng apply --manual
check "empty manual check completes" 0 "$rc"
eng undo
has "empty check preserves original reference" "#27" "$W/out"
hasnt "empty check does not assign an unrelated date" "taken before the update on" "$W/out"
for loader in grub systemd-boot; do
  fact bootloader="$loader"; eng undo
  has "$loader points to recorded snapshot" "#27" "$W/out"
done
echo invalid > "$W/state/snapshot-last"; eng undo
has "bad reference requires a manual check" "No recovery snapshot" "$W/out"
hasnt "bad reference never tells the user to restart" "1. Restart" "$W/out"

# The real panel uses administrator privileges. Supply its read-only list here.
fake sudo '
[ ! -e "$FAKE/denied" ] || exit 1
if [ "${3:-}" = review-recovery ]; then
  if [ -e "$FAKE/kernel-changed" ]; then echo kernel-mismatch; exit 3; fi
  [ "$4" = 27 ] && [ ! -e "$FAKE/boot-changed" ] || exit 3
  cat "$FAKE/result"
else
  cat "$FAKE/saved.json"
fi'
echo invalid > "$FAKE/result"
jq -n '{root: [range(27;45) | {number: ., date:"2026-01-01", type:"single", description:"Prime: before update"}]}' > "$FAKE/saved.json"
env PRIME_NO_PANEL=1 PATH="$FB:$PATH" FAKE="$FAKE" "$LAYER/bin/prime-snapshots" > "$W/out"
has "older recovery snapshot remains visible" "@row #27 " "$W/out"
hasnt "snapshot list does not advise a blind restart" "restart" "$W/out"

fake findmnt 'echo "btrfs rw,subvol=${ROOT_PATH:-/@}"'
fake btrfs-assistant 'exit 1'
review() {
  env HOME="$W/home" PRIME_PANEL=1 PRIME_UPDATES_STATE="$W/state" PATH="$FB:$PATH" \
    FAKE="$FAKE" ROOT_PATH="${1:-/@}" "$LAYER/bin/prime-update" --undo > "$W/out"
}
review
hasnt "invalid record blocks recovery" "@action" "$W/out"
echo 27 > "$W/state/snapshot-last"
review
hasnt "unverified description blocks recovery" "@action" "$W/out"
echo "2026-12-16 10:30" > "$FAKE/result"
: > "$FAKE/calls"
review
check "one authorization for review" 1 "$(grep -c "^sudo " "$FAKE/calls")"
has "review shows the number and time" "#27 from 2026-12-16 10:30" "$W/out"
has "offers the graphical review" $'@action Open Btrfs Assistant\tbtrfs-assistant' "$W/out"
hasnt "review never opens the app automatically" "btrfs-assistant" "$FAKE/calls"
echo "2026-12-16 10:30 trial" > "$FAKE/result"
review
has "supported layout offers a trial" "prime-snapshots --stage 27" "$W/out"
hasnt "automated path avoids manual restore" "btrfs-assistant" "$W/out"
hasnt "review cannot stage a trial by itself" "stage-recovery" "$FAKE/calls"
echo "2026-12-16 10:30" > "$FAKE/result"
touch "$FAKE/denied"
review
has "denied password gives a retry path" "try again with your password" "$W/out"
hasnt "denied password offers no restore" "@action" "$W/out"
rm "$FAKE/denied"
touch "$FAKE/boot-changed"
review
hasnt "changed startup files block restore shortcut" "@action" "$W/out"
has "unexplained refusal from earlier engines retains generic warning" "Couldn’t verify the saved system" "$W/out"
rm "$FAKE/boot-changed"
touch "$FAKE/kernel-changed"
review
has "panel identifies the snapshot with changed kernels" "@bad Snapshot #27 has different Linux kernels" "$W/out"
has "panel tells the user to leave the running system in place" "Keep your current system" "$W/out"
hasnt "kernel mismatch offers no trial or manual restore" "@action" "$W/out"
rm "$FAKE/kernel-changed"
review /@/.snapshots/27/snapshot
hasnt "already running a snapshot" "@action" "$W/out"
echo 28 > "$W/state/snapshot-last"
review
hasnt "expired snapshot blocks recovery" "@action" "$W/out"
echo 27 > "$W/state/snapshot-last"
echo 27 > "$W/state/recovery-required"
review
has "repair takes priority" "Do not restart" "$W/out"
hasnt "no restore during repair" "@action" "$W/out"

section "12. a service that broke with the update is noticed"
world units; cat > "$FB/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$FAKE/calls"
[ "${1:-}" = --failed ] && { grep -q upgraded "$FAKE/installed" && echo "bluetooth.service loaded failed failed"; exit 0; }
exit 1
EOF
eng cycle
check "result: attention" attention "$(status_of)"
has "names the service" "bluetooth.service" "$W/state/last-run.json"
has "tried restarting it" "systemctl restart bluetooth.service" "$FAKE/calls"
fake systemctl '[ "${1:-}" = --failed ] && { cat "$FAKE/failed" 2>/dev/null; exit 0; }; exit 1'

section "12a. the result says each part on its own, and reduced recovery is never a plain success"
field() { jq -r ".$1" "$W/state/last-run.json" 2>/dev/null; }
parts() { echo "$(field status) $(field install) $(field health) $(field snapshot_result) $(field startup_recovery) $(field restart) $(field personal_backup)"; }
# A systemd-boot computer: no snapshots in the boot menu, so everything depends on the verified copy.
sdboot() { world "$1"; fact bootloader=systemd-boot; }
line() { printf '%s\t%s' "$1" "$2"; }

sdboot capture-ok; touch "$FAKE/capture"; eng cycle
check "verified copy made: a kernel installs unattended" "ok completed passed created available yes not_included" "$(parts)"
eng result
has "result: installed" "$(line ok 'Installed: yes, 3 system update(s)')" "$W/out"
has "result: health" "$(line ok 'Health checks: passed')" "$W/out"
has "result: snapshot" "$(line ok 'Safety snapshot: created (#42)')" "$W/out"
has "result: startup recovery" "$(line ok 'Startup recovery: available')" "$W/out"
has "result: restart" "Restart: needed" "$W/out"
has "result: personal files are not covered" "Your own files: not backed up" "$W/out"
check "verified copy bound to this install" 42 "$(cut -d' ' -f1 "$W/state/snapshot-images")"

sdboot hold; echo 27 > "$W/state/snapshot-last"; echo "27 before" > "$W/state/snapshot-images"; HOUR=14; eng cycle
check "no verified copy: an unattended kernel update is held" 0 "$(installed)"
check "held: every part reported" "skipped not_installed not_run created unavailable no not_included" "$(parts)"
hasnt "held: signing keys and downloads wait too" 'pacman -S --needed\|pacman -Suw' "$FAKE/calls"
check "held: marked as waiting for a person" true "$(field held)"
has "held: tells the person" "NOTIFY\[normal\] Updates are waiting for you.*on hold" "$W/state/notifications.test"
check "held: the last install's recovery point is kept" "27 27 before" "$(cat "$W/state/snapshot-last" "$W/state/snapshot-images" | tr '\n' ' ' | sed 's/ $//')"
check "held: not counted as a failure" "" "$(cat "$W/state/failcount" 2>/dev/null)"
check "held: the next look is tomorrow, not every hour" "$NOW" "$(cat "$W/state/last-attempt")"
env PRIME_UPDATES_STATE="$W/state" "$LAYER/bin/prime-updates-settings" --status-line > "$W/out"
has "held: Settings says why" "on hold" "$W/out"
eng apply --manual
check "a person can still install it" 1 "$(installed)"
check "by hand: a warning, not a success" "attention completed passed created unavailable yes not_included" "$(parts)"
has "by hand: warned before installing" "Startup recovery is unavailable" "$W/out"
has "by hand: back up before restarting" "Back up your files before restarting" "$W/out"
has "by hand: machine-readable result" "RESULT attention" "$W/out"
eng result
has "by hand: startup recovery is flagged" "$(line bad 'Startup recovery: unavailable')" "$W/out"
has "by hand: health still reads as passed" "$(line ok 'Health checks: passed')" "$W/out"
env PRIME_UPDATES_STATE="$W/state" "$LAYER/bin/prime-updates-settings" --status-line > "$W/out"
has "by hand: the status line says recovery is reduced" "recovery is reduced" "$W/out"
hasnt "by hand: never 'all good'" "all good" "$W/out"

sdboot no-kernel; printf 'firefox 140\n' > "$FAKE/pending"; eng cycle
check "no verified copy, no kernel waiting: installs, with a warning" "attention completed passed created unavailable no not_included" "$(parts)"

sdboot repaired; echo 42 > "$W/state/recovery-required"; eng apply --manual
check "reduced recovery doesn't trap a repaired computer" "attention no" "$(field status) $([ -e "$W/state/recovery-required" ] && echo yes || echo no)"

world limine-nosync; echo snap-pac > "$FAKE/pkgs"; eng cycle
check "Limine without snapshots in its menu: kernel held" "0 unavailable" "$(installed) $(field startup_recovery)"
fake inotifywait
for boot in no yes; do
  world "grub-boot-$boot"; fact bootloader=grub; fact "boot_separate=$boot"; echo grub-btrfs >> "$FAKE/pkgs"
  fake systemctl '[ "${1:-}" = --failed ] && exit 0; [ "${1:-}" = is-enabled ]'
  eng cycle
  check "GRUB, /boot on its own partition: $boot" "$([ $boot = no ] && echo "1 available" || echo "0 unavailable")" "$(installed) $(field startup_recovery)"
done
# The same GRUB computer, with the real list of what is waiting: held before anything is touched.
world grub-early; fact bootloader=grub; fact boot_separate=yes; echo grub-btrfs >> "$FAKE/pkgs"
sed -i '/^repo_updates=/d' "$W/facts"; fake checkupdates 'cat "$FAKE/pending"'
echo 27 > "$W/state/snapshot-last"; HOUR=14; eng cycle
check "held early: every part reported, and no snapshot was taken" "skipped not_installed not_run not_attempted unavailable no not_included" "$(parts)"
hasnt "held early: the package lists were not refreshed" 'pacman -Sy' "$FAKE/calls"
hasnt "held early: nothing downloaded or installed" 'pacman -S --needed\|pacman -Suw\|pacman -Su ' "$FAKE/calls"
hasnt "held early: no snapshot command ran" 'snapper .*create' "$FAKE/calls"
check "held early: marked as waiting for a person" true "$(field held)"
has "held early: tells the person" "NOTIFY\[normal\] Updates are waiting for you.*on hold" "$W/state/notifications.test"
check "held early: the last install's recovery point is kept" 27 "$(cat "$W/state/snapshot-last")"
check "held early: not counted as a failure" "" "$(cat "$W/state/failcount" 2>/dev/null)"
check "held early: the next look is tomorrow, not every hour" "$NOW" "$(cat "$W/state/last-attempt")"
printf 'firefox 140\n' > "$FAKE/pending"; NOW=$((NOW+90000)); eng cycle
check "no kernel waiting on that computer: installs, with a warning" "attention completed passed created unavailable no not_included" "$(parts)"
printf 'linux-cachyos 7.0 -> 7.1 [ignored]\nfirefox 140\n' > "$FAKE/pending"; NOW=$((NOW+90000)); eng cycle
check "a kernel the person told pacman to ignore doesn't hold the rest" "attention completed" "$(field status) $(field install)"
rm -f "$FB/checkupdates"
fake systemctl '[ "${1:-}" = --failed ] && { cat "$FAKE/failed" 2>/dev/null; exit 0; }; exit 1'

world snapfail; touch "$FAKE/fail_snap"; eng apply --manual
check "snapshot failed: nothing installed, and it says so" "failed not_installed not_run failed not_checked no not_included" "$(parts)"
has "snapshot failed: clear warning" "Couldn't take a safety snapshot" "$W/out"
eng result
has "snapshot failed: flagged on its own line" "$(line bad 'Safety snapshot: failed')" "$W/out"
has "snapshot failed: not installed" "$(line bad 'Installed: no')" "$W/out"
world nosnap; fact root_fs=ext4; eng apply --manual
check "no snapshots on this disk: a warning, not a success" "attention completed passed unavailable unavailable yes not_included" "$(parts)"
world snapoff; sed -i 's/^SNAPSHOTS=.*/SNAPSHOTS=off/' "$W/updates.conf"; eng apply --manual
check "snapshots switched off: a warning, not a success" "attention off" "$(field status) $(field snapshot_result)"
world nothing; : > "$FAKE/pending"; eng apply --manual
check "nothing to install: still a plain success" "ok nothing_to_install passed created not_checked no not_included" "$(parts)"
echo '{"status":"ok","updates":3}' > "$W/state/last-run.json"; eng result
check "a record from an older Prime claims nothing" "1 0" "$rc $(wc -c < "$W/out")"

section "13. manual run (prime-update) and safety refusals"
world locked; HOUR=14; touch "$W/db.lck"; eng apply --manual
check "manual run skips an ambiguous lock" 2 "$rc"
check "ambiguous lock stays in place" yes "$(test -f "$W/db.lck" && echo yes)"
check "ambiguous lock prevents installation" 0 "$(installed)"
world concurrent; HOUR=14
{
  flock -n 9
  eng apply --manual
  check "a simultaneous Prime update is skipped" 2 "$rc"
  has "a simultaneous Prime update is explained" "Another Prime update is running" "$W/out"
} 9>"$W/state/apply.lock"
world manual; HOUR=14; fact away_minutes=0; eng apply --manual
check "manual run installs even while you work" 1 "$(installed)"
has "machine-readable result for prime-update" "RESULT ok" "$W/out"
world guard; ALLOW=no eng cycle
check "without the consent flag: refuses (exit 3)" 3 "$rc"
hasnt "…and runs no pacman" "pacman" "$FAKE/calls" 2>/dev/null
world lowdisk; fact free_gb=2; eng apply --manual
check "2 GB free: refuses" 2 "$rc"; hasnt "…before touching pacman" "pacman -Sy" "$FAKE/calls"
world esp; fact boot_free_mb=60; eng apply --manual
check "boot partition nearly full: refuses" 2 "$rc"
world realcmd; env HOME="$W/home" PRIME_TEST_ALLOW_NONROOT=1 PRIME_ALLOW_REAL_SYSTEM_CHANGES=yes PRIME_UPDATES_STATE="$W/state" \
  PRIME_UPDATES_CONF="$W/updates.conf" "$ENGINE" cycle >/dev/null 2>&1; rc=$?
if command -v pacman >/dev/null; then check "test mode with the real pacman on PATH: refuses (exit 99)" 99 "$rc"; fi

section "14. settings are validated (they are read by a root service)"
world set; eng set POLICY=ask WINDOW_START=1; check "valid settings saved" 0 "$rc"
has "POLICY=ask written" "^POLICY=ask" "$W/updates.conf"
eng set 'POLICY=auto;rm -rf /'; check "injection refused" 2 "$rc"
eng set WINDOW_START=25; check "hour 25 refused" 2 "$rc"
eng set EVIL=1; check "unknown key refused" 2 "$rc"
echo 'POLICY=$(touch '"$W"'/pwned)' >> "$W/updates.conf"; eng status
check "config is parsed, never executed" no "$([ -e "$W/pwned" ] && echo yes || echo no)"

section "15. prime-update-policy (used by the welcome flow and the assistant)"
world pol
pol() { env PRIME_TEST_ALLOW_NONROOT=1 PRIME_UPDATES_CONF="$W/updates.conf" PRIME_UPDATES_STATE="$W/state" \
        PRIME_UPDATES_ENGINE="$ENGINE" PATH="$FB:$PATH" FAKE="$FAKE" "$LAYER/bin/prime-update-policy" "$@" 2>/dev/null; }
check "get: default is automatic" automatic "$(pol get)"
pol set ask >/dev/null; check "set ask → exit 0" 0 "$?"; check "get: ask" ask "$(pol get)"
pol set off >/dev/null; check "get: off" off "$(pol get)"
pol set security >/dev/null; check "get: security" security "$(pol get)"
pol set automatic >/dev/null; check "set automatic → get automatic" automatic "$(pol get)"
pol set sometimes >/dev/null; check "nonsense value → exit 2" 2 "$?"

section "16. install-system.sh into a scratch root"
R="$T/root"; bash "$LAYER/system/install-system.sh" install --root "$R" --user alex --policy ask > "$T/inst.out" 2>&1
check "install exits 0" 0 "$?"
for f in usr/local/lib/prime-linux/prime-recovery usr/local/lib/prime-linux/prime-system-update usr/local/lib/prime-linux/prime-security \
         usr/local/lib/prime-linux/prime-aur-query \
         etc/systemd/system/prime-system-update.service etc/systemd/system/prime-system-update.timer \
         etc/pacman.d/hooks/zz-prime-desktop-backup.hook usr/share/libalpm/scripts/prime-desktop-backup-all \
         etc/prime/updates.conf etc/sysctl.d/90-prime-security.conf; do
  [ -e "$R/$f" ] && good "/$f" || nope "/$f missing"
done
has "policy set from the installer" "^POLICY=ask" "$R/etc/prime/updates.conf"
has "AUR user set" "^MAIN_USER=alex" "$R/etc/prime/updates.conf"
check "timer enabled for first boot" yes "$([ -L "$R/etc/systemd/system/timers.target.wants/prime-system-update.timer" ] && echo yes || echo no)"
has "firewall retry is gated by pending state" "^ConditionPathExists=/var/lib/prime-linux/security-pending" "$R/etc/systemd/system/prime-security-retry.service"
has "retry consumes the marker before running" "^ExecStartPre=/usr/bin/unlink /var/lib/prime-linux/security-pending" "$R/etc/systemd/system/prime-security-retry.service"
has "retry uses root-owned settings" "^ExecStart=/usr/local/lib/prime-linux/prime-security apply" "$R/etc/systemd/system/prime-security-retry.service"
has "service carries the consent flag" "PRIME_ALLOW_REAL_SYSTEM_CHANGES=yes" "$R/etc/systemd/system/prime-system-update.service"
has "service runs the root-owned copy, not a home folder" "ExecStart=/usr/local/lib/prime-linux/" "$R/etc/systemd/system/prime-system-update.service"
bash "$LAYER/system/install-system.sh" needs-update --root "$R" >/dev/null; check "needs-update: current" 0 "$?"
sed -i 's/^POLICY=.*/POLICY=off/' "$R/etc/prime/updates.conf"
bash "$LAYER/system/install-system.sh" install --root "$R" >/dev/null 2>&1
has "re-install keeps the person's settings" "^POLICY=off" "$R/etc/prime/updates.conf"
echo '# changed' >> "$R/usr/local/lib/prime-linux/prime-system-update"
bash "$LAYER/system/install-system.sh" needs-update --root "$R" >/dev/null; check "needs-update: notices a stale copy" 1 "$?"
bash "$LAYER/system/install-system.sh" uninstall --root "$R" >/dev/null 2>&1
check "uninstall leaves no files" 0 "$(find "$R" -type f | wc -l)"

section "17. pacman backup hook: runs nothing from home folders, archives are private"
H="$T/hookhome"; mkdir -p "$H/.local/share/prime-linux/layer/bin" "$H/.config/prime" "$H/.config/hypr"
echo secret > "$H/.config/prime/ai.key"; echo x > "$H/.config/hypr/hyprland.conf"
printf '#!/bin/sh\ntouch %s/USER-CODE-RAN\n' "$T" > "$H/.local/share/prime-linux/layer/bin/prime-desktop-backup"
chmod +x "$H/.local/share/prime-linux/layer/bin/prime-desktop-backup"
printf '#!/bin/sh\necho "alex:x:%s:%s::%s:/bin/bash"\n' "$(id -u)" "$(id -g)" "$H" > "$FB/getent"; chmod +x "$FB/getent"
env PATH="$FB:$PATH" FAKE="$T" bash "$LAYER/system/libalpm/prime-desktop-backup-all"; check "hook exits 0" 0 "$?"
arc="$(ls "$H"/.config-backups/desktop/*_before-update.tar.gz 2>/dev/null | head -1)"
[ -n "$arc" ] && good "settings archived (restore menu format)" || nope "no archive written"
check "user's own script was NOT run" no "$([ -e "$T/USER-CODE-RAN" ] && echo yes || echo no)"
check "archive readable only by its owner" 600 "$(stat -c %a "$arc" 2>/dev/null)"
check "backup folder private" 700 "$(stat -c %a "$H/.config-backups/desktop" 2>/dev/null)"
check "API key not in the archive" 0 "$(tar -tzf "$arc" 2>/dev/null | grep -c ai.key)"
has "ran as the user through runuser" "runuser -u alex" "$T/calls"

section "18. prime-security"
SH="$T/sechome"; mkdir -p "$SH/.config/prime" "$SH/.config-backups"; chmod 755 "$SH/.config/prime" "$SH/.config-backups"
chmod 700 "$SH"; echo k > "$SH/.config/prime/ai.key"; chmod 644 "$SH/.config/prime/ai.key"
U="$T/ufw"; mkdir -p "$U"; echo ENABLED=yes > "$U/ufw.conf"
printf '%s\n' '### tuple ### allow any 22 0.0.0.0/0 any 0.0.0.0/0 in' \
  '### tuple ### allow udp 5353 0.0.0.0/0 any 192.168.0.0/16 in comment=50' > "$U/user.rules"
: > "$U/user6.rules"                         # ufw always has both rule files
# the firewall is on (ufw enabled and its service running, as on CachyOS), SSH is off:
# no answer may come from this machine's own systemd
SB="$T/secbin"; mkdir -p "$SB"
printf '#!/bin/sh\ncase "$*" in *is-enabled*ufw.service*|*is-active*ufw.service*) exit 0 ;; esac\nexit 1\n' > "$SB/systemctl"; chmod +x "$SB/systemctl"
sec() { env HOME="$SH" PRIME_UFW_DIR="$U" PATH="$SB:$PATH" "$LAYER/bin/prime-security" "$@" 2>/dev/null; }
sec status --tsv > "$T/sec.tsv"
has "private files flagged" "Readable by other accounts" "$T/sec.tsv"
has "port open to every network flagged" "Open to every network.*22/any" "$T/sec.tsv"
has "LAN-only rule counted as home network" "1 firewall rule lets devices on your home network" "$T/sec.tsv"
sec fix-permissions >/dev/null
check "ai.key now 600" 600 "$(stat -c %a "$SH/.config/prime/ai.key")"
check "~/.config/prime now private" 700 "$(stat -c %a "$SH/.config/prime")"
sec status --tsv > "$T/sec2.tsv"; hasnt "no longer flagged" "Readable by other accounts" "$T/sec2.tsv"
env PRIME_SEC_ROOT="$T/secroot" PRIME_TEST_ALLOW_NONROOT=1 "$LAYER/bin/prime-security" apply >/dev/null 2>&1
has "apply installs the network protections file" "send_redirects = 0" "$T/secroot/etc/sysctl.d/90-prime-security.conf"
hasnt "hardening never disables user namespaces (Flatpak/Steam need them)" "^kernel.unprivileged_userns_clone" "$T/secroot/etc/sysctl.d/90-prime-security.conf"

printf '\n%s%d passed, %d failed%s\n' "$c_b" "$pass" "$fail" "$c_r"
[ "$fail" -eq 0 ]

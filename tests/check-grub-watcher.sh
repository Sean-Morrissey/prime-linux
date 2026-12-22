#!/usr/bin/env bash
# tests/check-grub-watcher.sh — the system installer switches a boot menu's
# snapshot service on only for the boot menu actually in use, only when it can work
# and only when Prime is the one introducing it: GRUB's watcher (grub-btrfsd) on a
# computer that starts with GRUB, Limine's limine-snapper-sync on one that starts
# with Limine, each on a first install with the unit, a btrfs root with snapshots
# and (for GRUB) inotifywait. A service switched off or masked on a computer Prime
# is already on is left as it is, a service that won't start is switched back off
# (no failed unit), and every skip says why in one line. The boot menu comes from
# the updater's one detection, checked here for GRUB only, systemd-boot only,
# Limine only, GRUB files left next to an active systemd-boot, and unknown. The
# installer's own functions and the updater run against stand-in commands, a fake
# /sys and a fake root: nothing on this computer changes.
#   bash tests/check-grub-watcher.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -8; fail=$((fail+1)); fi; }
IS="$L/system/install-system.sh"; EN="$L/system/updates/prime-system-update"

# the installer's say() and boot-menu review functions, exactly as shipped
{ sed -n '/^say() {/p;/^GRUB_REVIEWED=/p' "$IS"
  for f in bootloader_in_use starts_with boot_unit_state boot_unit_on snapshots_ready review_limine_snapper_sync undo_old_grub_watcher review_grub_btrfsd; do
    sed -n "/^$f() {/,/^}/p" "$IS"; done; } > "$T/fn.sh"
ck "the installer has both reviews" "grep -q '^review_grub_btrfsd()' '$T/fn.sh' && grep -q '^review_limine_snapper_sync()' '$T/fn.sh'"
ck "the installer calls them with the first-install flag" \
   "grep -q 'review_limine_snapper_sync \"\$fresh\"; review_grub_btrfsd \"\$fresh\"' '$IS'"
ck "the installer never switches either service on anywhere else" \
   "! grep -E 'enable (--now )?(grub-btrfsd|limine-snapper-sync)' '$IS' && [ \$(grep -c 'systemctl enable --now \"\$2\"' '$IS') = 1 ] \
    && [ \$(grep -c 'boot_unit_on \"\$L\"' '$IS') = 2 ]"
ck "the installer asks the updater which boot menu is in use (one detection)" \
   "grep -q 'prime-system-update\" bootloader' '$IS' && ! sed -n '/^review_grub_btrfsd() {/,/^}/p;/^review_limine_snapper_sync() {/,/^}/p' '$IS' | grep -n 'boot/grub'"

mkdir -p "$T/fake" "$T/sys"
for t in bash env grep sed cat mkdir touch rm printf tail tr od ls head cut sort dirname readlink id basename date; do p="$(command -v "$t")" && ln -sf "$p" "$T/sys/$t"; done
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$T/fake/$1"; chmod +x "$T/fake/$1"; }
# pacman -Qq NAME: installed when $FK/pkg-NAME exists
fake pacman 'echo "pacman $*" >> "$LOG"; [ "$1" = -Qq ] && [ $# = 2 ] && [ -e "$FK/pkg-$2" ]'
fake findmnt 'cat "$FK/fstype" 2>/dev/null'
# systemctl: $FK/enabled-UNIT holds the unit file state, $FK/active-UNIT its
# run state; $FK/nostart-UNIT makes it fail to start, the way grub-btrfsd does
# without inotifywait
fake systemctl 'echo "systemctl $*" >> "$LOG"
u="${@: -1}"; u="${u%.service}"
case "$1 ${2:-}" in
  "is-enabled "*) if [ -e "$FK/enabled-$u" ]; then cat "$FK/enabled-$u"; [ "$(cat "$FK/enabled-$u")" = enabled ]; else echo not-found; exit 1; fi ;;
  "enable --now") [ -e "$FK/enabled-$u" ] || exit 1; echo enabled > "$FK/enabled-$u"
                  if [ -e "$FK/nostart-$u" ]; then echo failed > "$FK/active-$u"; exit 1; fi; echo active > "$FK/active-$u" ;;
  "disable --now") echo disabled > "$FK/enabled-$u"; [ "$(cat "$FK/active-$u" 2>/dev/null)" = failed ] || echo inactive > "$FK/active-$u" ;;
  "reset-failed "*) [ "$(cat "$FK/active-$u" 2>/dev/null)" = failed ] && echo inactive > "$FK/active-$u"; exit 0 ;;
  "is-failed "*) [ "$(cat "$FK/active-$u" 2>/dev/null)" = failed ] ;;
  *) exit 1 ;; esac'
fake inotifywait-real 'exit 0'
fake btrfs-assistant 'exit 0'
fake snapper 'exit 0'

# firmware variables as the kernel shows them: 4 attribute bytes, then the value
u16() { local s="$1" i; for ((i=0; i<${#s}; i++)); do printf '%s\0' "${s:i:1}"; done; }
EV="$T/root/sys/firmware/efi/efivars"; G=8be4df61-93ca-11d2-aa0d-00e098032b8c
loaderinfo() { { printf '\x06\0\0\0'; u16 "$1"; printf '\0\0'; } > "$EV/LoaderInfo-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f"; }
bootentry() { # bootentry DESCRIPTION FILEPATH [NUMBER] → Boot0003 (or Boot<NUMBER>, 4 hex digits), made the current boot
  local n="${3:-0003}"
  printf "\\x07\\0\\0\\0\\x${n:2:2}\\x${n:0:2}" > "$EV/BootCurrent-$G"   # little-endian, as the firmware stores it
  { printf '\x07\0\0\0\x01\0\0\0\x74\0'; u16 "$1"; printf '\0\0\x04\x01\x2a\0\x01\0\0\0'; u16 "$2"; printf '\0\0\x7f\xff\x04\0'; } > "$EV/Boot$n-$G"
}
# the boot menu states (each on top of an empty fake root)
uefi() { mkdir -p "$EV"; printf '\x07\0\0\0\x00\x00' > "$EV/BootOrder-$G"; }
state_grub()      { uefi; bootentry GRUB '\EFI\GRUB\grubx64.efi'; mkdir -p "$T/root/boot/grub"; : > "$T/root/boot/grub/grub.cfg"; }
state_grub_bli()  { state_grub; loaderinfo 'GRUB 2.16'; }   # GRUB with its bli module (seen on Arch's 2.16)
state_grub_removable() { uefi; bootentry 'UEFI QEMU HARDDISK' '\EFI\BOOT\BOOTX64.EFI'; mkdir -p "$T/root/boot/grub" "$T/root/boot/loader/entries"; }
state_grub_bios() { mkdir -p "$T/root/boot/grub" "$T/root/boot/loader/entries"; }
state_sdboot()    { uefi; loaderinfo 'systemd-boot 258.3-1-arch'; bootentry 'Linux Boot Manager' '\EFI\systemd\systemd-bootx64.efi'; mkdir -p "$T/root/boot/loader/entries"; }
state_sdboot_leftover() { state_sdboot; mkdir -p "$T/root/boot/grub"; : > "$T/root/boot/grub/grub.cfg"; }
state_sdboot_leftover_novars() { mkdir -p "$T/root/sys/firmware/efi" "$T/root/boot/loader/entries" "$T/root/boot/grub"; }
state_limine()    { uefi; loaderinfo 'Limine 10.6.3'; bootentry Limine '\EFI\Limine\limine_x64.efi'; : > "$T/root/boot/limine.conf"; : > "$T/state/pkg-limine"; }
state_limine_files() { mkdir -p "$T/root/sys/firmware/efi/efivars"; : > "$T/root/boot/limine.conf"; : > "$T/state/pkg-limine"; }
state_limine_leftover_grub_novars() { state_limine_files; mkdir -p "$T/root/boot/grub"; }
# GRUB's entry numbered 000A with Limine's files also on disk: only the firmware
# can pick, and efivarfs names are uppercase hex (Boot000A, never Boot000a)
state_grub_000a() { uefi; bootentry GRUB '\EFI\GRUB\grubx64.efi' 000A; mkdir -p "$T/root/boot/grub"; : > "$T/root/boot/limine.conf"; }
state_refind()    { uefi; bootentry 'rEFInd Boot Manager' '\EFI\refind\refind_x64.efi'; }
state_unknown()   { :; }

# scenario: a fresh computer with everything present; flags then knock one piece out
setup() { # setup BOOTSTATE
  rm -rf "${T:?}/root" "$T/state" "$T/log" "$T/fake/inotifywait"; mkdir -p "$T/root/boot" "$T/root/etc/snapper/configs" "$T/state"
  : > "$T/root/etc/snapper/configs/root"; echo btrfs > "$T/state/fstype"
  for p in grub grub-btrfs limine-snapper-sync; do : > "$T/state/pkg-$p"; done     # grub-btrfs needs grub: on every Prime computer
  for u in grub-btrfsd limine-snapper-sync; do echo disabled > "$T/state/enabled-$u"; echo inactive > "$T/state/active-$u"; done
  cp "$T/fake/inotifywait-real" "$T/fake/inotifywait"; : > "$T/log"
  "state_$1"
}
run_env() { env -i PATH="$T/fake:$T/sys" LOG="$T/log" FK="$T/state" SYS="$T/root" LAYER="$L" \
  PRIME_TEST_ALLOW_NONROOT=1 PRIME_BOOTLOADER_ROOT="$T/root" PRIME_UPDATES_CONF=/nonexistent PRIME_UPDATES_STATE="$T/upd" "$@"; }
loader() { run_env bash "$EN" bootloader 2>/dev/null; }
review() { # review FRESH [grub|limine|both] → output in $T/said
  local which="${2:-grub}" c
  case "$which" in grub) c="review_grub_btrfsd $1" ;; limine) c="review_limine_snapper_sync $1" ;; both) c="review_limine_snapper_sync $1; review_grub_btrfsd $1" ;; esac
  run_env bash -c ". '$T/fn.sh'; $c" > "$T/said" 2>&1 </dev/null
}
enabled() { grep -qx "systemctl enable --now ${1:-grub-btrfsd}.service" "$T/log"; }
unit() { cat "$T/state/$1-${2:-grub-btrfsd}"; }
nofailed() { ! grep -qx failed "$T/state"/active-*; }
oneline() { [ "$(grep -c . "$T/said")" = 1 ] && grep -q "^    ${2:-GRUB snapshot watcher}: $1" "$T/said"; }
said() { grep -q "^    $1" "$T/said"; }

echo "-- which boot menu is in use (the updater's detection)"
for c in "grub grub" "grub_bli grub" "grub_removable grub" "grub_bios grub" "sdboot systemd-boot" "sdboot_leftover systemd-boot" \
         "sdboot_leftover_novars unknown" "limine limine" "limine_files limine" "limine_leftover_grub_novars unknown" \
         "refind refind" "unknown unknown" "grub_000a grub"; do
  set -- $c; setup "$1"
  ck "$1 → $2" "[ \"\$(loader)\" = $2 ]"
done
setup sdboot_leftover; rm "$EV/LoaderInfo-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f"
ck "systemd-boot entries + GRUB files, firmware readable without LoaderInfo, current entry names systemd: systemd-boot" "[ \"\$(loader)\" = systemd-boot ]"
setup grub_removable; rm -rf "$T/root/boot/grub"
ck "firmware readable, no LoaderInfo, only systemd-boot entries left on disk: not systemd-boot (it always signs its boot)" "[ \"\$(loader)\" = unknown ]"
ck "the health check's boot-menu repair uses this same detection" \
   "grep -q 'prime-system-update\" bootloader' '$L/bin/prime-fix'"

echo "-- GRUB snapshot watcher (grub-btrfsd)"
setup grub; review 1
ck "GRUB in use, fresh install, everything present: switched on, says so" "enabled && oneline 'on ' && [ \"\$(unit active)\" = active ] && nofailed"
setup grub_removable; review 1
ck "GRUB in use (removable entry, systemd-boot leftovers): switched on" "enabled && oneline 'on '"
setup grub; rm "$T/fake/inotifywait"; review 1
ck "GRUB in use, inotifywait missing: not switched on, names inotify-tools" "! enabled && oneline 'not switched on.*inotify-tools' && nofailed"
setup sdboot_leftover; review 1
ck "systemd-boot + grub package + leftover /boot/grub: not switched on, says it starts with systemd-boot" \
   "! enabled && oneline 'skipped, this computer starts with systemd-boot' && [ \"\$(unit enabled)\" = disabled ] && nofailed"
setup sdboot; review 1
ck "systemd-boot only: not switched on, says why" "! enabled && oneline 'skipped, this computer starts with systemd-boot'"
setup limine; review 1
ck "Limine in use: GRUB's watcher not switched on, says why" "! enabled && oneline 'skipped, this computer starts with Limine'"
setup sdboot_leftover_novars; review 1
ck "boot menu unknown (GRUB files and systemd-boot entries, no firmware answer): not switched on, says so" \
   "! enabled && oneline 'skipped, Prime could not tell which boot menu'"
setup grub; review 0
ck "already on Prime and switched off: left off, says why" "! enabled && oneline 'left off' && [ \"\$(unit enabled)\" = disabled ]"
setup grub; rm "$T/fake/inotifywait"; review 0
ck "already on Prime, switched off, inotifywait missing: still left off" "! enabled && oneline 'left off'"
setup grub; echo masked > "$T/state/enabled-grub-btrfsd"; review 1
ck "masked, even on a first install: left masked, says so" "! enabled && oneline 'left masked'"
setup grub; echo enabled > "$T/state/enabled-grub-btrfsd"; review 0
ck "already on: nothing to do, nothing said" "! enabled && [ ! -s '$T/said' ]"
setup grub; rm -f "$T/state/enabled-grub-btrfsd"; review 1
ck "no grub-btrfsd unit: skipped, says it isn't installed" "! enabled && oneline 'skipped.*not installed'"
setup grub; echo ext4 > "$T/state/fstype"; review 1
ck "root disk not btrfs: skipped, says so" "! enabled && oneline 'skipped.*not btrfs'"
setup grub; rm "$T/root/etc/snapper/configs/root"; review 1
ck "no system snapshots: skipped, says so" "! enabled && oneline 'skipped.*snapshots are not set up'"
setup grub; : > "$T/state/nostart-grub-btrfsd"; review 1
ck "GRUB in use, the watcher won't start: switched back off, no failed unit, says so" \
   "enabled && oneline 'could not be started' && [ \"\$(unit enabled)\" = disabled ] && nofailed"
setup grub; rm "$T/state/pkg-grub-btrfs"; review 1
ck "grub-btrfs not installed: untouched and quiet" "! enabled && [ ! -s '$T/said' ] && ! grep -q '^systemctl' '$T/log'"

echo "-- once, on the update: a watcher an older Prime switched on beside another boot menu"
MK="$T/root/var/lib/prime-linux/grub-btrfsd-reviewed"
setup sdboot_leftover; echo enabled > "$T/state/enabled-grub-btrfsd"; echo failed > "$T/state/active-grub-btrfsd"; review 0
ck "update, systemd-boot + leftover /boot/grub, watcher on and failing: switched off, failure cleared, says why" \
   "[ \"\$(unit enabled)\" = disabled ] && nofailed && oneline 'switched off, this computer starts with systemd-boot' && [ -e '$MK' ]"
echo enabled > "$T/state/enabled-grub-btrfsd"; : > "$T/log"; review 0
ck "switched on again by the administrator after that: left on (once per computer)" \
   "[ \"\$(unit enabled)\" = enabled ] && ! grep -q 'systemctl disable' '$T/log' && oneline 'skipped, this computer starts with systemd-boot'"
setup limine; mkdir -p "$T/root/boot/grub"; echo enabled > "$T/state/enabled-grub-btrfsd"; review 0
ck "update, Limine + leftover /boot/grub, watcher on: switched off" "[ \"\$(unit enabled)\" = disabled ] && oneline 'switched off, this computer starts with Limine'"
setup sdboot_leftover; echo enabled > "$T/state/enabled-grub-btrfsd"; review 1
ck "first install, systemd-boot, watcher already on: Prime didn't do it, left on" "[ \"\$(unit enabled)\" = enabled ] && ! grep -q 'systemctl disable' '$T/log' && [ -e '$MK' ]"
setup sdboot_leftover_novars; echo enabled > "$T/state/enabled-grub-btrfsd"; review 0
ck "update, boot menu unknown, watcher on: left on, the one-time correction not used up" "[ \"\$(unit enabled)\" = enabled ] && ! grep -q 'systemctl disable' '$T/log' && [ ! -e '$MK' ]"
mkdir -p "$EV"; printf '\x07\0\0\0\x00\x00' > "$EV/BootOrder-$G"; loaderinfo 'systemd-boot 258.3-1-arch'; : > "$T/log"; review 0
ck "…a later update that is sure it is systemd-boot still makes the correction" \
   "[ \"\$(unit enabled)\" = disabled ] && oneline 'switched off, this computer starts with systemd-boot' && [ -e '$MK' ]"
setup sdboot; echo enabled > "$T/state/enabled-grub-btrfsd"; review 0
ck "update, systemd-boot without a /boot/grub folder, watcher on: not the old mistake, left on" "[ \"\$(unit enabled)\" = enabled ] && ! grep -q 'systemctl disable' '$T/log'"
setup sdboot_leftover; echo masked > "$T/state/enabled-grub-btrfsd"; review 0
ck "update, systemd-boot, watcher masked: left masked" "[ \"\$(unit enabled)\" = masked ] && ! grep -q 'systemctl disable' '$T/log'"
setup grub; echo enabled > "$T/state/enabled-grub-btrfsd"; review 0
ck "update, GRUB in use, watcher on: left on, nothing said" "[ \"\$(unit enabled)\" = enabled ] && [ ! -s '$T/said' ]"

echo "-- Limine snapshot entries (limine-snapper-sync)"
LS="Limine snapshot entries"
setup limine; review 1 limine
ck "Limine in use, fresh install, everything present: switched on, says so" "enabled limine-snapper-sync && oneline 'on ' '$LS' && nofailed"
setup limine_files; review 1 limine
ck "Limine in use (known from its files): switched on" "enabled limine-snapper-sync && oneline 'on ' '$LS'"
setup sdboot_leftover; review 1 limine
ck "systemd-boot in use: not switched on, says why" "! enabled limine-snapper-sync && oneline 'skipped, this computer starts with systemd-boot' '$LS'"
setup grub; review 1 limine
ck "GRUB in use: not switched on, says why" "! enabled limine-snapper-sync && oneline 'skipped, this computer starts with GRUB' '$LS'"
setup unknown; review 1 limine
ck "boot menu unknown: not switched on, says so" "! enabled limine-snapper-sync && oneline 'skipped, Prime could not tell' '$LS'"
setup limine; review 0 limine
ck "already on Prime and switched off: left off (an administrator's choice)" \
   "! enabled limine-snapper-sync && oneline 'left off' '$LS' && [ \"\$(unit enabled limine-snapper-sync)\" = disabled ]"
setup limine; echo masked > "$T/state/enabled-limine-snapper-sync"; review 1 limine
ck "masked: left masked" "! enabled limine-snapper-sync && oneline 'left masked' '$LS'"
setup limine; echo enabled > "$T/state/enabled-limine-snapper-sync"; review 0 limine
ck "already on: nothing to do, nothing said (re-runs no longer enable it again)" "! enabled limine-snapper-sync && [ ! -s '$T/said' ]"
setup limine; rm "$T/root/etc/snapper/configs/root"; review 1 limine
ck "no system snapshots: skipped, says so" "! enabled limine-snapper-sync && oneline 'skipped.*snapshots are not set up' '$LS'"
setup limine; echo ext4 > "$T/state/fstype"; review 1 limine
ck "root disk not btrfs: skipped, says so" "! enabled limine-snapper-sync && oneline 'skipped.*not btrfs' '$LS'"
setup limine; : > "$T/state/nostart-limine-snapper-sync"; review 1 limine
ck "won't start: switched back off, no failed unit" "oneline 'could not be started' '$LS' && [ \"\$(unit enabled limine-snapper-sync)\" = disabled ] && nofailed"
setup limine; rm "$T/state/pkg-limine-snapper-sync"; review 1 limine
ck "limine-snapper-sync not installed: untouched and quiet" "! enabled limine-snapper-sync && [ ! -s '$T/said' ]"

echo "-- a clean install, both reviews together: the right one on, the other off, nothing failed"
setup grub; review 1 both
ck "GRUB computer: watcher on, Limine's skipped" "enabled && ! enabled limine-snapper-sync && said 'GRUB snapshot watcher: on' && said '$LS: skipped, this computer starts with GRUB' && nofailed"
setup sdboot_leftover; review 1 both
ck "systemd-boot computer with GRUB leftovers: both off, two reasons, nothing failed" \
   "! enabled && ! enabled limine-snapper-sync && [ \$(grep -c 'starts with systemd-boot' '$T/said') = 2 ] && nofailed"
setup limine; review 1 both
ck "Limine computer: Limine's on, GRUB's watcher skipped" "enabled limine-snapper-sync && ! enabled && said 'GRUB snapshot watcher: skipped, this computer starts with Limine'"

echo "-- the health check and Check and fix"
printf 'root_fs=btrfs\nsnapper_root=yes\n' > "$T/facts"
rows() { : > "$T/state/pkg-snap-pac"; run_env PRIME_FACTS_FILE="$T/facts" bash "$EN" snapshots --tsv > "$T/rows" 2>&1; }
setup sdboot_leftover; rows
ck "systemd-boot + leftover GRUB: no problem reported, no boot-menu button, GRUB not mentioned" \
   "! grep -q '^bad' '$T/rows' && ! cut -f4 '$T/rows' | grep -qx boot-menu && ! grep -qi grub '$T/rows' && grep -q 'Undo the last update' '$T/rows'"
setup sdboot_leftover; echo enabled > "$T/state/enabled-grub-btrfsd"; rows
ck "systemd-boot with the watcher switched on by someone: still nothing about GRUB" "! grep -q '^bad' '$T/rows' && ! grep -qi grub '$T/rows'"
setup sdboot_leftover; run_env PRIME_FIX_DRY=1 bash "$L/bin/prime-fix" boot-menu > "$T/plan" 2>&1
ck "systemd-boot + leftover GRUB: the boot-menu repair never plans grub-btrfsd" "! grep -q grub-btrfsd '$T/plan'"
setup grub; run_env PRIME_FIX_DRY=1 bash "$L/bin/prime-fix" boot-menu > "$T/plan" 2>&1
ck "GRUB in use: the boot-menu repair installs inotify-tools, then the watcher" "grep -q 'grub-btrfs inotify-tools && systemctl enable --now grub-btrfsd.service' '$T/plan'"
setup grub; rows
ck "GRUB in use, watcher off: reported, with the boot-menu button" "grep -qP '^bad\t.*\tboot-menu$' '$T/rows'"
setup grub; echo enabled > "$T/state/enabled-grub-btrfsd"; rm "$T/fake/inotifywait"; rows
ck "GRUB in use, watcher on without inotifywait: reported" "grep -qP '^bad\t.*a part it needs is missing' '$T/rows'"
setup grub; echo enabled > "$T/state/enabled-grub-btrfsd"; rows
ck "GRUB in use, watcher on with inotifywait: ok" "grep -qP '^ok\tSnapshots appear in the boot menu \(GRUB' '$T/rows' && ! grep -qP '^bad' '$T/rows'"

ck "inotify-tools sits next to grub-btrfs in both package lists" \
   "for f in os/arch/packages.txt os/cachyos/archiso/packages_prime.x86_64; do grep -A1 -x grub-btrfs \"$REPO/\$f\" | grep -qx inotify-tools || exit 1; done"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

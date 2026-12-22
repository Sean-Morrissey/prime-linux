#!/usr/bin/env bash
# install-system.sh — put Prime Linux's system pieces in place (run as root).
#
#   install-system.sh install [--user NAME] [--policy auto|ask|security|off]
#                             [--no-enable] [--no-security]
#   install-system.sh uninstall      remove everything this installed
#   install-system.sh main-user --user NAME   make NAME the computer's main account
#   install-system.sh forget-user --user NAME NAME no longer uses Prime (prime-uninstall)
#   install-system.sh status         what is installed, and is it current
#   install-system.sh needs-update   exit 1 if the installed copies are older than this
#                                    checkout (no root needed; prime-update uses it)
#   --root DIR                       install under DIR instead of / (tests; no systemctl)
#
# Safe to re-run. Everything that runs as root is COPIED here, root-owned, from
# the layer — nothing root runs ever lives in a home folder, so no account can
# change what the nightly updater or the pacman hook execute.
#
# What it installs:
#   /usr/local/lib/prime-linux/prime-system-update       the updater (and prime-security)
#   /usr/local/lib/prime-linux/prime-locale-gen          adds a language (Settings, through pkexec)
#   /usr/local/lib/prime-linux/prime-lid                 what closing the lid does (Settings, through pkexec)
#   /etc/systemd/system/prime-system-update.{service,timer}
#   /etc/prime/updates.conf                              settings (kept if it exists)
#   /etc/pacman.d/hooks/zz-prime-desktop-backup.hook     + /usr/share/libalpm/scripts/prime-desktop-backup-all
#   /etc/sysctl.d/90-prime-security.conf + firewall      (prime-security apply)
#   File History: snapper "home" config + timers         (prime-file-history setup)
# And once, on computers from before rc.3: LACT's service (graphics card fans and
# power), which the installer used to switch on everywhere, is switched off unless
# an account here uses the Gaming pack (review_lactd).
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
LAYER="$(readlink -f "$HERE/..")"
ROOT=""; USER_NAME=""; POLICY=""; ENABLE=1; SECURITY=1
cmd="${1:-}"; shift 2>/dev/null || true
while [ $# -gt 0 ]; do
  case "$1" in
    --root)   [ $# -ge 2 ] || { echo "--root requires an argument" >&2; exit 2; }; ROOT="${2%/}"; shift ;;
    --user)   [ $# -ge 2 ] || { echo "--user requires an argument" >&2; exit 2; }; USER_NAME="$2"; shift ;;
    --policy) [ $# -ge 2 ] || { echo "--policy requires an argument" >&2; exit 2; }; POLICY="$2"; shift ;;
    --no-enable) ENABLE=0 ;;
    --no-security) SECURITY=0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac; shift
done
case "$POLICY" in ""|auto|ask|security|off) ;; automatic) POLICY=auto ;; *) echo "policy must be auto, ask, security or off" >&2; exit 2 ;; esac

LIB=/usr/local/lib/prime-linux
# source (relative to layer/) → destination, mode
FILES=(
  "system/updates/prime-system-update|$LIB/prime-system-update|755"
  "system/updates/prime-aur-query|$LIB/prime-aur-query|755"
  "system/updates/prime-recovery|$LIB/prime-recovery|755"
  "system/locale/prime-locale-gen|$LIB/prime-locale-gen|755"
  "system/power/prime-lid|$LIB/prime-lid|755"
  "system/security/prime-security-retry.service|/etc/systemd/system/prime-security-retry.service|644"
  "bin/prime-security|$LIB/prime-security|755"
  "bin/prime-file-history|$LIB/prime-file-history|755"
  "system/security/90-prime-security.conf|$LIB/90-prime-security.conf|644"
  "system/updates/prime-system-update.service|/etc/systemd/system/prime-system-update.service|644"
  "system/updates/prime-system-update.timer|/etc/systemd/system/prime-system-update.timer|644"
  "system/libalpm/prime-desktop-backup-all|/usr/share/libalpm/scripts/prime-desktop-backup-all|755"
  "system/zz-prime-desktop-backup.hook|/etc/pacman.d/hooks/zz-prime-desktop-backup.hook|644"
  "system/login/prime-vm-display|/etc/systemd/user-environment-generators/70-prime-vm-display|755"
  "system/wayland-sessions/prime.desktop|/usr/share/wayland-sessions/prime.desktop|644"
  "system/login/sddm-prime/Main.qml|/usr/share/sddm/themes/prime/Main.qml|644"
  "system/login/sddm-prime/metadata.desktop|/usr/share/sddm/themes/prime/metadata.desktop|644"
  "system/login/sddm-prime/theme.conf|/usr/share/sddm/themes/prime/theme.conf|644"
  "wallpapers/prime-tide.jpg|/usr/share/sddm/themes/prime/background.jpg|644"
  "system/login/sddm-prime.conf|/etc/sddm.conf.d/prime-theme.conf|644"
)
MANIFEST="$ROOT/var/lib/prime-linux/system-files"
# a file that was already there, and not Prime's, is kept here and put back by uninstall
SAVED="$ROOT/var/lib/prime-linux/saved"
live() { [ -z "$ROOT" ] && [ -d /run/systemd/system ]; }
say() { printf '    %s\n' "$*"; }
need_root() { [ "$(id -u)" = 0 ] || [ -n "$ROOT" ] || { echo "run this as root (sudo)" >&2; exit 4; }; }

stale_files() { # prints destinations whose installed copy differs from the layer
  local f src dst
  for f in "${FILES[@]}"; do
    IFS='|' read -r src dst _ <<<"$f"
    cmp -s "$LAYER/$src" "$ROOT$dst" || echo "$dst"
  done
}

# hyprpm cannot prompt for administrator access from a background login hook.
# Prepare only a new, private account directory under a root-controlled parent.
prepare_plugin_cache() {
  local base=/var/cache/hyprpm user="$USER_NAME" uid gid
  [[ "$user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || return 1
  uid=$(id -u "$user") && gid=$(id -g "$user") || return 1
  if [ ! -e "$base" ]; then mkdir -m 755 -- "$base" || return 1; fi
  [ ! -L "$base" ] && [ -d "$base" ] || return 1
  if [ -e "$base/$user" ] || [ -L "$base/$user" ]; then
    # Never change ownership or permissions of existing caches.
    [ ! -L "$base/$user" ] && [ -d "$base/$user" ] && [ "$(stat -c %u "$base/$user")" = "$uid" ]
    return
  fi
  [[ "$(stat -c %u:%a "$base")" =~ ^0:7[05][05]$ ]] || return 1
  mkdir -m 700 -- "$base/$user" && chown -h "$uid:$gid" "$base/$user"
}

# same_copy <a> <b>: the same symlink, or the same bytes
same_copy() {
  if [ -L "$1" ] || [ -L "$2" ]; then [ -L "$1" ] && [ -L "$2" ] && [ "$(readlink "$1")" = "$(readlink "$2")" ]
  else cmp -s "$1" "$2"; fi
}
# keep_copy <file> <saved>: copied to <saved>.prime-tmp, checked, then renamed into place
keep_copy() {
  local tmp="$2.prime-tmp"
  mkdir -p "$(dirname "$2")" && chmod 700 "$SAVED" || return 1
  rm -f "$tmp"
  if cp -a "$1" "$tmp" && same_copy "$1" "$tmp" && mv -fT "$tmp" "$2"; then return 0; fi
  rm -f "$tmp"; return 1
}

install_all() {
  need_root
  local f src dst mode changed=0 prev=""
  mkdir -p "$(dirname "$MANIFEST")"
  [ -r "$MANIFEST" ] && prev="$(cat "$MANIFEST")"
  : > "$MANIFEST.new"
  for f in "${FILES[@]}"; do
    IFS='|' read -r src dst mode <<<"$f"
    # someone else's file in a place Prime now uses (a login theme called "prime", an
    # administrator's sddm setting): keep it, once, before Prime's goes there. The copy is
    # made beside its place, checked, and only then given its name, so a copy cut short
    # (a full disk, a stop) is never taken for the original. A kept copy that doesn't
    # match a file Prime hasn't replaced yet is one of those: it's made again.
    if { [ -e "$ROOT$dst" ] || [ -L "$ROOT$dst" ]; } && ! grep -qxF "$dst" <<<"$prev" \
       && { ! { [ -e "$SAVED$dst" ] || [ -L "$SAVED$dst" ]; } \
            || ! { same_copy "$SAVED$dst" "$ROOT$dst" || cmp -s "$LAYER/$src" "$ROOT$dst"; }; }; then
      keep_copy "$ROOT$dst" "$SAVED$dst" \
        || { echo "could not keep a copy of $dst — nothing was replaced" >&2; rm -f "$MANIFEST.new"; return 1; }
    fi
    if ! cmp -s "$LAYER/$src" "$ROOT$dst"; then
      if [ -n "$ROOT" ]; then
        install -D -m "$mode" "$LAYER/$src" "$ROOT$dst" || { echo "could not install $dst" >&2; return 1; }
      else
        install -D -o 0 -g 0 -m "$mode" "$LAYER/$src" "$ROOT$dst" || { echo "could not install $dst" >&2; return 1; }
      fi
      changed=1
      # on record at once: if this install stops before the end, the next one knows this
      # file is Prime's and doesn't take it for someone else's original
      grep -qxF "$dst" "$MANIFEST" 2>/dev/null || echo "$dst" >> "$MANIFEST"
    fi
    echo "$dst" >> "$MANIFEST.new"
  done
  mv -f "$MANIFEST.new" "$MANIFEST"
  say "updater, nightly service and pacman hook in place"

  if [ -z "$ROOT" ] && [ -n "$USER_NAME" ] && command -v hyprpm >/dev/null; then
    prepare_plugin_cache || say "Cannot prepare the existing title-bar cache. Check its ownership."
  fi

  # settings: created once, then they belong to the person
  local conf="$ROOT/etc/prime/updates.conf"
  if [ ! -e "$conf" ]; then install -D -m 644 "$LAYER/system/updates/updates.conf" "$conf"; say "settings: $conf (new)"
  else say "settings: $conf (kept)"; fi
  local sets=()
  [ -n "$POLICY" ] && sets+=("POLICY=$POLICY")
  # the computer's main account is the first one that installed Prime: a second
  # account installing later must not take over (whose AUR updates get checked)
  if [ -n "$USER_NAME" ] && [[ "$USER_NAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && ! grep -qE '^MAIN_USER=.' "$conf"; then
    sets+=("MAIN_USER=$USER_NAME")
  fi
  [ ${#sets[@]} -gt 0 ] && sed_set "$conf" "${sets[@]}"     # values validated above
  mkdir -p "$ROOT/var/lib/prime-linux/updates"; chmod 755 "$ROOT/var/lib/prime-linux" "$ROOT/var/lib/prime-linux/updates"
  # which accounts use Prime: home folders are private, so this list (readable by
  # everyone, written only here) is how one account knows another still needs the
  # shared pieces. Installs from before the list existed: the main account counts.
  local main_; main_="$(sed -n 's/^MAIN_USER=//p' "$conf" | tail -1)"
  [ -n "$main_" ] && remember_user "$main_"
  [ -n "$USER_NAME" ] && [[ "$USER_NAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && remember_user "$USER_NAME"
  local fresh=0
  [ -e "$ROOT/var/lib/prime-linux/updates/installed-at" ] || { fresh=1; date +%s > "$ROOT/var/lib/prime-linux/updates/installed-at"; }
  review_lactd "$fresh"

  local policy; policy="$(sed -n 's/^POLICY=//p' "$conf" | tail -1)"
  if live; then
    systemctl daemon-reload
    if [ "$ENABLE" = 1 ] && [ "${policy:-auto}" != off ]; then
      systemctl enable --now prime-system-update.timer >/dev/null 2>&1 && say "automatic updates: on (${policy:-auto})"
    else
      systemctl disable --now prime-system-update.timer >/dev/null 2>&1; say "automatic updates: off"
    fi
  else
    say "automatic updates: ${policy:-auto} (service is enabled at first boot)"
    [ "$ENABLE" = 1 ] && [ "${policy:-auto}" != off ] && mkdir -p "$ROOT/etc/systemd/system/timers.target.wants" \
      && ln -sfn /etc/systemd/system/prime-system-update.timer "$ROOT/etc/systemd/system/timers.target.wants/prime-system-update.timer"
  fi
  # System snapshots on the root btrfs disk (if snapper is present and root isn't configured yet)
  if live && [ "$(findmnt -no FSTYPE / 2>/dev/null)" = btrfs ] && command -v snapper >/dev/null; then
    if [ ! -e /etc/snapper/configs/root ] && snapper --no-dbus -c root create-config / >/dev/null 2>&1; then
      say "system snapshots: on (snapper root)"
    fi
  fi
  # the boot menu's snapshot list (Limine's or GRUB's): only for the boot menu in
  # use, only where it can work and only when Prime introduces it
  if live; then review_limine_snapper_sync "$fresh"; review_grub_btrfsd "$fresh"; fi
  # File History: automatic snapshots of the home disk (btrfs only; says so otherwise)
  if live; then "$LIB/prime-file-history" setup ${USER_NAME:+--user "$USER_NAME"} | sed 's/^  /    /'; fi
  if [ "$SECURITY" = 1 ]; then
    local marker="$ROOT/var/lib/prime-linux/security-pending"
    if PRIME_SEC_ROOT="$ROOT" PRIME_TEST_ALLOW_NONROOT="$([ -n "$ROOT" ] && echo 1 || echo 0)" "$ROOT$LIB/prime-security" apply | sed 's/^  /    /' | tail -n +2; then
      rm -f "$marker"
    elif live && [ ! -d "/usr/lib/modules/$(uname -r)" ] && command -v ufw >/dev/null; then
      # The kernel was replaced during installation. Filter modules for the
      # running version may no longer be available. Retry once at next boot.
      systemctl enable prime-security-retry.service >/dev/null 2>&1 || return 1
      touch "$marker" || return 1
      say "Firewall setup is incomplete. Prime will retry once at the next boot."
    else
      say "Security setup failed. Open Check and fix before joining a public network."
      return 1
    fi
  fi
  return 0
}

USERS_FILE="$ROOT/var/lib/prime-linux/users"
LACTD_REVIEWED="$ROOT/var/lib/prime-linux/lactd-reviewed"
LACTD_WANTS="$ROOT/etc/systemd/system/multi-user.target.wants/lactd.service"
# home_of NAME: that account's home folder (under --root: from DIR/etc/passwd)
home_of() {
  local h
  if [ -n "$ROOT" ]; then h="$(awk -F: -v u="$1" '$1 == u { print $6; exit }' "$ROOT/etc/passwd" 2>/dev/null)"
  else h="$(getent passwd "$1" | cut -d: -f6)"; fi
  [ -n "$h" ] && printf '%s%s\n' "$ROOT" "$h"
}
# Before rc.3 the installer switched LACT's root service on wherever lact was
# installed. Packs ask before running anything as root, so it now comes with the
# Gaming pack and starts the first time someone opens it. Once per computer: if the
# service is on and no Prime account here has the Gaming pack on, switch it off and
# say so (the package stays). Done only once, so a later choice is never undone; a
# first install (review_lactd 1) never switched it on, so it leaves it as it is.
review_lactd() {
  [ -e "$LACTD_REVIEWED" ] && return 0
  local u h known=0 gaming=0 enabled=0
  if [ "${1:-0}" = 1 ]; then mkdir -p "$(dirname "$LACTD_REVIEWED")" && : > "$LACTD_REVIEWED"; return 0; fi
  while read -r u; do
    [[ "$u" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || continue
    h="$(home_of "$u")" && [ -d "$h" ] || continue
    known=1
    grep -qx gaming "$h/.config/prime/addons" 2>/dev/null && gaming=1
  done < <({ cat "$USERS_FILE" 2>/dev/null; echo "$USER_NAME"; } | sort -u)
  [ $known = 1 ] || return 0                     # no account to ask: decide next time
  if live; then systemctl is-enabled --quiet lactd.service 2>/dev/null && enabled=1
  else [ -L "$LACTD_WANTS" ] && enabled=1; fi
  if [ $enabled = 1 ] && [ $gaming = 0 ]; then
    if live; then systemctl disable --now lactd.service >/dev/null 2>&1 || return 0
    else rm -f "$LACTD_WANTS"; fi
    say "Graphics card fans and power (LACT) switched off: it now comes with the Gaming pack and starts when you open it"
  fi
  mkdir -p "$(dirname "$LACTD_REVIEWED")" && : > "$LACTD_REVIEWED"
}
# The boot menu in use comes from the updater's own detection, the one the health
# check and Check and fix's boot-menu repair use, so the three always agree. A
# /boot/grub folder or the grub package proves nothing: grub-btrfs pulls grub onto
# every Prime computer, and old GRUB files stay behind on systemd-boot and Limine.
bootloader_in_use() {
  local b; b="$(bash "$LAYER/system/updates/prime-system-update" bootloader 2>/dev/null)"
  case "$b" in limine|systemd-boot|grub|refind) echo "$b" ;; *) echo unknown ;; esac
}
starts_with() { # starts_with LOADER -> the end of a one-line reason
  case "$1" in
    systemd-boot) echo "this computer starts with systemd-boot" ;;
    limine) echo "this computer starts with Limine" ;;
    grub)   echo "this computer starts with GRUB" ;;
    refind) echo "this computer starts with rEFInd" ;;
    *)      echo "Prime could not tell which boot menu this computer starts with" ;;
  esac
}
# A snapshot service for the boot menu (GRUB's grub-btrfsd, Limine's
# limine-snapper-sync) is switched on only when Prime is the one introducing it:
# a first Prime install on this computer, that boot menu is the one in use,
# every prerequisite is present (the unit, a btrfs root with snapper snapshots,
# for GRUB inotifywait from inotify-tools) and nobody has masked it. On a
# computer Prime is already on, a disabled service is an administrator's choice
# and is left alone. A service that won't start is switched back off, so no
# failed unit stays behind. Each skip says why in one line. SYS is "" here;
# tests point it at a fake root.
SYS=""
boot_unit_state() { # boot_unit_state LABEL UNIT FRESH -> 0 when the caller may switch it on
  local state; state="$(systemctl is-enabled "$2" 2>/dev/null)"
  case "$state" in
    enabled|enabled-runtime|static|indirect|alias|linked|linked-runtime) return 1 ;;   # already decided
    masked|masked-runtime) say "$1: left masked, as set on this computer"; return 1 ;;
    disabled) ;;
    *) say "$1: skipped, $2 is not installed"; return 1 ;;
  esac
  if [ "${3:-0}" != 1 ]; then say "$1: left off, it was switched off on this computer before this update"; return 1; fi
  return 0
}
boot_unit_on() { # boot_unit_on LABEL UNIT WHAT-IT-DOES
  if systemctl enable --now "$2" >/dev/null 2>&1; then say "$1: on ($3)"; return 0; fi
  systemctl disable --now "$2" >/dev/null 2>&1; systemctl reset-failed "$2" >/dev/null 2>&1
  say "$1: could not be started, so it was left off. Check and fix shows the boot menu status"
}
snapshots_ready() { # snapshots_ready LABEL -> btrfs root with snapper's root config, or says why not
  if [ "$(findmnt -no FSTYPE / 2>/dev/null)" != btrfs ]; then say "$1: skipped, the root disk is not btrfs"; return 1; fi
  if [ ! -e "$SYS/etc/snapper/configs/root" ]; then say "$1: skipped, system snapshots are not set up"; return 1; fi
}
review_limine_snapper_sync() { # review_limine_snapper_sync FRESH(0|1)
  local L="Limine snapshot entries" loader
  pacman -Qq limine-snapper-sync >/dev/null 2>&1 || return 0   # not a Limine snapshot setup
  loader="$(bootloader_in_use)"
  if [ "$loader" != limine ]; then say "$L: skipped, $(starts_with "$loader")"; return 0; fi
  snapshots_ready "$L" || return 0
  boot_unit_state "$L" limine-snapper-sync.service "${1:-0}" || return 0
  boot_unit_on "$L" limine-snapper-sync.service "new snapshots appear in the boot menu"
  return 0
}
# rc.5 and older switched the watcher on wherever grub-btrfs and a /boot/grub
# folder were present, which includes systemd-boot and Limine computers with GRUB
# files left over. Once per computer, on an update (never a first install), when
# the boot menu in use is known not to be GRUB and that old condition still
# holds, switch it back off and say so. Done once, so a later choice stands. An
# update that can't tell the boot menu doesn't use up that one time.
GRUB_REVIEWED="var/lib/prime-linux/grub-btrfsd-reviewed"
undo_old_grub_watcher() { # undo_old_grub_watcher FRESH LOADER -> 0 when it switched the watcher off
  [ -e "$SYS/$GRUB_REVIEWED" ] && return 1
  if [ "${1:-0}" != 1 ]; then
    case "$2" in systemd-boot|limine|refind) ;; *) return 1 ;; esac  # only when the answer is sure
  fi
  mkdir -p "$(dirname "$SYS/$GRUB_REVIEWED")" && : > "$SYS/$GRUB_REVIEWED"
  [ "${1:-0}" = 1 ] && return 1                                   # Prime never switched it on here
  [ -d "$SYS/boot/grub" ] || return 1                             # not what the old installer keyed on
  [ "$(systemctl is-enabled grub-btrfsd.service 2>/dev/null)" = enabled ] || return 1
  systemctl disable --now grub-btrfsd.service >/dev/null 2>&1 || return 1
  systemctl reset-failed grub-btrfsd.service >/dev/null 2>&1
  say "GRUB snapshot watcher: switched off, $(starts_with "$2") (an earlier Prime switched it on because GRUB files were left on the disk)"
}
review_grub_btrfsd() { # review_grub_btrfsd FRESH(0|1)
  local L="GRUB snapshot watcher" loader
  pacman -Qq grub-btrfs >/dev/null 2>&1 || return 0            # not a GRUB snapshot setup
  loader="$(bootloader_in_use)"
  if [ "$loader" != grub ]; then
    undo_old_grub_watcher "${1:-0}" "$loader" || say "$L: skipped, $(starts_with "$loader")"
    return 0
  fi
  snapshots_ready "$L" || return 0
  boot_unit_state "$L" grub-btrfsd.service "${1:-0}" || return 0
  if ! command -v inotifywait >/dev/null 2>&1; then
    say "$L: not switched on, it needs inotifywait (package inotify-tools)"; return 0
  fi
  boot_unit_on "$L" grub-btrfsd.service "new snapshots appear in the boot menu"
  return 0
}
remember_user() { # remember_user NAME — once, kept sorted
  mkdir -p "$(dirname "$USERS_FILE")"
  { cat "$USERS_FILE" 2>/dev/null; echo "$1"; } | grep -E '^[a-z_][a-z0-9_-]{0,31}$' | sort -u > "$USERS_FILE.new"
  chmod 644 "$USERS_FILE.new"; mv -f "$USERS_FILE.new" "$USERS_FILE"
}

sed_set() { # fallback when the updater can't run here: same validation, plain edit
  local conf="$1" kv; shift
  for kv in "$@"; do
    if grep -q "^${kv%%=*}=" "$conf"; then sed -i "s|^${kv%%=*}=.*|$kv|" "$conf"; else echo "$kv" >> "$conf"; fi
  done
}

uninstall_all() {
  need_root
  if live; then
    systemctl disable --now prime-system-update.timer >/dev/null 2>&1
    systemctl disable prime-security-retry.service >/dev/null 2>&1
  fi
  local f
  if [ -r "$MANIFEST" ]; then while read -r f; do [ -n "$f" ] && rm -f "$ROOT$f"; done < "$MANIFEST"
  else for f in "${FILES[@]}"; do IFS='|' read -r _ f _ <<<"$f"; rm -f "$ROOT$f"; done; fi
  local unrestored=0
  if [ -d "$SAVED" ]; then                                          # what was there before Prime, back in place
    find "$SAVED" -name '*.prime-tmp' -delete 2>/dev/null            # a copy that never finished isn't one
    while IFS= read -r -d '' f; do
      f="${f#"$SAVED"}"
      if ! { mkdir -p "$(dirname "$ROOT$f")" && cp -a "$SAVED$f" "$ROOT$f" && same_copy "$SAVED$f" "$ROOT$f"; }; then
        echo "could not put back $f (a copy is in $SAVED)" >&2; unrestored=1
      fi
    done < <(find "$SAVED" \( -type f -o -type l \) -print0)
  fi
  rmdir "$ROOT/usr/share/sddm/themes/prime" 2>/dev/null || true      # the login theme's folder, once empty
  rm -f "$ROOT/etc/sysctl.d/90-prime-security.conf" "$ROOT/etc/systemd/system/timers.target.wants/prime-system-update.timer"
  rm -f "$ROOT/etc/prime/updates.conf"
  find "$ROOT/var/lib/prime-linux" -mindepth 1 -maxdepth 1 ! -name saved -exec rm -rf {} + 2>/dev/null
  # the kept copies go only once every one is back
  if [ -d "$SAVED" ] && (cd "$SAVED" && find . \( -type f -o -type l \) -print0 | while IFS= read -r -d '' f; do
         cmp -s "$f" "$ROOT/${f#./}" || exit 1; done); then
    rm -rf "$SAVED"
  fi
  rmdir "$ROOT/var/lib/prime-linux" 2>/dev/null
  rmdir "$ROOT$LIB" "$ROOT/etc/prime" 2>/dev/null
  live && systemctl daemon-reload
  if [ $unrestored = 1 ]; then
    echo "Prime's system pieces are taken out, but not every file from before Prime could be put back — see above" >&2
    return 1
  fi
  say "Prime's system pieces removed (the firewall stays on — it is CachyOS's default too)"
}

case "$cmd" in
  install)      install_all ;;
  forget-user)  # an account left Prime (prime-uninstall): prints how many still use it
    need_root
    [[ "$USER_NAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { echo "forget-user needs --user NAME" >&2; exit 2; }
    if [ -f "$USERS_FILE" ]; then grep -vx "$USER_NAME" "$USERS_FILE" > "$USERS_FILE.new"; chmod 644 "$USERS_FILE.new"; mv -f "$USERS_FILE.new" "$USERS_FILE"; fi
    n="$(grep -c . "$USERS_FILE" 2>/dev/null)"; echo "${n:-0}"
    exit 0 ;;
  main-user)    # hand the "main account" role on (prime-uninstall, when its owner leaves)
    need_root
    [[ "$USER_NAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { echo "main-user needs --user NAME" >&2; exit 2; }
    [ -f "$ROOT/etc/prime/updates.conf" ] && sed_set "$ROOT/etc/prime/updates.conf" "MAIN_USER=$USER_NAME"
    exit 0 ;;
  uninstall)    uninstall_all ;;
  needs-update) s="$(stale_files)"; [ -e "$LACTD_REVIEWED" ] || s="${s:+$s
}graphics card service review (once)"
                [ -z "$s" ] && exit 0; printf '%s\n' "$s"; exit 1 ;;
  status)
    s="$(stale_files)"
    if [ -z "$s" ]; then echo "Prime system pieces: installed and current"
    else echo "Prime system pieces: missing or older than this copy:"; printf '  %s\n' $s; fi
    live && echo "nightly timer: $(systemctl is-enabled prime-system-update.timer 2>/dev/null)" ;;
  *) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac

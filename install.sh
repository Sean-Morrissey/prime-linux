#!/usr/bin/env bash
# Prime Linux installer — turns a CachyOS (or Arch) install into Prime Linux.
#
#   bash install.sh                 install for the current user
#   bash install.sh --dry-run       say exactly what would happen, change nothing
#   bash install.sh --fresh         redo every step (default: an unfinished
#                                   install picks up where it stopped)
#   bash install.sh --graphical     used by the signed-release setup window
#   bash install.sh --yes           don't stop to ask anything (automation)
#   bash install.sh --no-packages   skip pacman (tests, or packages already in place)
#   bash install.sh --trust-new-key=FINGERPRINT
#                                   move an installed Prime to a new release key, once
#                                   (docs/INSTALL.md, "Moving a computer to the new release key")
#
# Only a signed Prime release installs. Testers can install unsigned code (main, a
# feature branch) with PRIME_ALLOW_DEVELOPMENT=1 in front of the command.
#
# Run it as your normal user — it asks for your password once, for packages.
# Safe to re-run. Anything of yours it replaces is copied to
# ~/.config-backups/prime-install-<time>/ first, and everything it does is
# written down so `prime-uninstall` can put your settings back (packages stay
# unless you add --packages).
# A full log goes to ~/.local/state/prime/logs/.
set -euo pipefail

PRIME_HOME="$HOME/.local/share/prime-linux"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/prime"
PROGRESS="$STATE_DIR/install.progress"   # which steps finished (resume)
MANIFEST="$STATE_DIR/install.manifest"   # what we changed (uninstall)
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$HOME/.config-backups/prime-install-$STAMP"
TOTAL=8
DRY=0; PKGS=1; FRESH=0; YES=0; GRAPHICAL=0; MOVE=0; NEW_KEY=""
for a in "$@"; do
    case "$a" in
        --dry-run)     DRY=1 ;;
        --no-packages) PKGS=0 ;;
        --fresh)       FRESH=1 ;;
        --graphical)   GRAPHICAL=1; YES=1 ;;
        --yes|-y)      YES=1 ;;
        --trust-new-key|--trust-new-key=*) MOVE=1; NEW_KEY="${a#--trust-new-key}"; NEW_KEY="${NEW_KEY#=}" ;;
        -h|--help)     sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done

if [ "$GRAPHICAL" = 1 ]; then
    [ -x "${SUDO_ASKPASS:-}" ] || { echo "The password window is unavailable." >&2; exit 1; }
    sudo() { command sudo -A "$@"; }
fi

A=$'\e[38;2;248;113;113m'; D=$'\e[2m'; B=$'\e[1m'; G=$'\e[32m'; R=$'\e[0m'
[ -t 1 ] || { A=""; D=""; B=""; G=""; R=""; }
N=0
step() { N=$((N+1)); printf '\n%s[%d/%d]%s %s%s%s\n' "$A" "$N" "$TOTAL" "$R" "$B" "$*" "$R"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    %s✓%s %s\n' "$G" "$R" "$*"; }
warn() { printf '    %s!%s %s\n' "$A" "$R" "$*"; }
die()  { printf '\n  %s✗ %s%s\n' "$A" "$*" "$R" >&2; [ -n "${LOG:-}" ] && printf '    The full log is %s\n' "$LOG" >&2; exit 1; }
run()  { if [ $DRY = 1 ]; then printf '    %s[dry-run]%s %s\n' "$D" "$R" "$*"; else "$@"; fi; }
note() { [ $DRY = 1 ] || printf '%s\n' "$*" >> "$MANIFEST"; }   # remember a change for prime-uninstall
done_step() { [ $DRY = 1 ] || echo "step $1" >> "$PROGRESS"; }
skip_step() { [ "$RESUME" = 1 ] && grep -qx "step $1" "$PROGRESS" 2>/dev/null; }
ask_yes() {   # ask_yes "question" → 0 for yes; --yes and dry runs answer yes
    [ $YES = 1 ] || [ $DRY = 1 ] && return 0
    local ans; read -rp "    $1 [Y/n] " ans </dev/tty || return 0; [ -z "$ans" ] || [ "${ans,,}" = y ] || [ "${ans,,}" = yes ]
}

# what this computer has (read-only tests; docs/PACKS.md). detect.sh is loaded after the
# preflight: an old clone that hands over must not need anything but this file
browser_pkg() {   # firefox when this computer has no web browser at all. Not in packages.txt:
    detect_test browser || echo firefox   # a browser of yours stays the one; prime-update never adds it
}
suggest_report() {   # the packs that fit this computer, and why. Lists only: Welcome offers them
    local s
    s="$(bash "$SRC/layer/bin/prime-addon" suggest 2>/dev/null)" || return 0
    s="$(grep -v 'Nothing to suggest' <<<"$s" | sed -E 's/^ +[a-z0-9_-]+ +//' | grep . || true)"
    [ -n "$s" ] || return 0
    info "Suggested for this computer:"
    while IFS= read -r line; do info "  $line"; done <<<"$s"
    info "Welcome offers these at your first login. Nothing is switched on until you choose it."
}

# ── preflight ────────────────────────────────────────────────────────────────
[ "$(id -u)" -ne 0 ] || { echo "Run this as your normal user, not root (it uses sudo when it needs to)." >&2; exit 1; }
[ -n "${HOME:-}" ] && [ "$HOME" != / ] && [ -d "$HOME" ] || { echo "HOME is not set." >&2; exit 1; }

# The hand move to a new release key (the block further down). Every refusal ends here.
stay() { printf '\n  %s✗ %s%s\n' "$A" "$1" "$R" >&2; shift; [ $# = 0 ] || printf '    %s\n' "$@" >&2
         printf '    Nothing was changed. The steps are in docs/INSTALL.md, "Moving a computer to the new release key".\n' >&2; exit 1; }
if [ $MOVE = 1 ]; then
    [ -n "$NEW_KEY" ] || stay "No fingerprint was given." "Compare the new key's fingerprint with the published one, then put it after --trust-new-key="
    [[ "$NEW_KEY" =~ ^[0-9A-Fa-f]{40}$ ]] || stay "That is not a complete key fingerprint." "It must be 40 characters without spaces, using only 0 to 9 and A to F."
    NEW_KEY="${NEW_KEY^^}"
    unset PRIME_ALLOW_DOWNGRADE     # never together with a change of key
fi

# Never take Prime back in time. The clone made for the first install
# (~/prime-linux) doesn't update itself, so running its install.sh again weeks
# later used to put that old copy over everything prime-update had brought since,
# and after the repo's history was restarted prime-update couldn't climb back.
# A source older than the installed copy hands over to the installed copy's own
# installer. PRIME_ALLOW_DOWNGRADE=1 installs it anyway (testing an old version).
if [ "$SRC" != "$PRIME_HOME" ] && [ -f "$PRIME_HOME/install.sh" ] && [ "${PRIME_ALLOW_DOWNGRADE:-0}" != 1 ] \
   && have_c="$(git -C "$PRIME_HOME" rev-parse -q --verify HEAD 2>/dev/null)" \
   && src_c="$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null)" && [ "$have_c" != "$src_c" ]; then
    behind=0
    if git -C "$PRIME_HOME" merge-base --is-ancestor "$src_c" "$have_c" 2>/dev/null; then behind=1
    elif ! git -C "$PRIME_HOME" merge-base --is-ancestor "$have_c" "$src_c" 2>/dev/null; then
        # not one line of history (diverged, or a restarted history): the older date loses
        [ "$(git -C "$SRC" log -1 --format=%ct "$src_c")" -lt "$(git -C "$PRIME_HOME" log -1 --format=%ct "$have_c")" ] && behind=1
    fi
    if [ $behind = 1 ]; then
        [ $MOVE = 0 ] || stay "This release ($(git -C "$SRC" log -1 --format='%cs' "$src_c")) is older than the Prime on this computer ($(git -C "$PRIME_HOME" log -1 --format='%cs' "$have_c"))." "Prime never goes back to an older version."
        printf '\n  %s!%s %s is an older Prime Linux (%s) than the one installed (%s).\n' "$A" "$R" "${SRC/#$HOME/\~}" \
            "$(git -C "$SRC" log -1 --format='%cs' "$src_c")" "$(git -C "$PRIME_HOME" log -1 --format='%cs' "$have_c")"
        printf '    Using the installed one instead: the installer never takes Prime back to an older version.\n'
        printf '    (Newest version: prime-update. Really install the older one: PRIME_ALLOW_DOWNGRADE=1 bash %s/install.sh)\n' "${SRC/#$HOME/\~}"
        exec bash "$PRIME_HOME/install.sh" "$@"
    fi
fi

# The hand move: this computer trusts only a key whose passphrase is lost, so no
# update can bring it the new one (docs/RELEASE.md, "If the key is lost or stolen").
# The person compared the new key's fingerprint with the published one and typed it.
# The key that made the signature must be exactly that one, and a primary key: not
# another key in the download that carries it as a subkey, nor a subkey of it. No
# PRIME_* setting changes that. Then it is an ordinary Prime update: same channel, same update
# address, and the new version's own updater does the rest, so settings stay.
if [ $MOVE = 1 ]; then
    CHANNEL="$(git -C "$PRIME_HOME" symbolic-ref --short -q HEAD 2>/dev/null || true)"
    case "$CHANNEL" in stable|stable-managed) ;; *) stay "There is no Prime on this computer that follows signed releases, so there is no key to change." "Install Prime the usual way instead." ;; esac
    [ -e "$SRC/.git" ] || stay "This folder has no release signature to check." "Get the release with git, as the steps show."
    from="$(git -C "$SRC" symbolic-ref --short -q HEAD || true)"
    case "$from" in stable|stable-managed|"") ;; *) stay "This copy is on '$from', a development branch, not a release." ;; esac
    [ -n "$(git -C "$SRC" tag --points-at HEAD --list 'v*')" ] || stay "This copy is not a tagged Prime release."
    ring="$(mktemp -d)"; trap 'gpgconf --homedir "$ring" --kill all >/dev/null 2>&1 || true; rm -rf "$ring"' EXIT
    gpg --homedir "$ring" --batch --quiet --import < "$SRC/layer/system/release/release-keys.asc" 2>/dev/null || true
    [[ " $(gpg --homedir "$ring" --batch --list-keys --with-colons 2>/dev/null | awk -F: '$1 == "pub" {p=1} $1 == "fpr" && p {printf "%s ", $10; p=0}')" == *" $NEW_KEY "* ]] \
        || stay "This release does not contain a key with the fingerprint you gave." "Check the fingerprint again. If it is right, don't use this download."
    gpg --homedir "$ring" --batch --armor --export "$NEW_KEY" > "$ring/only.asc"
    verdict="$(PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS="$ring/only.asc" bash "$SRC/layer/bin/prime-release-verify" "$SRC" HEAD 2>&1)" \
        || stay "This release is not signed by the key with the fingerprint you gave." "Don't use this download."
    tag="${verdict#verified: }"; tag="${tag%% *}"
    # GnuPG's own record of the signature: VALIDSIG <key that signed> … <its primary key>
    signer="$(GNUPGHOME="$ring" git -C "$SRC" -c gpg.format=openpgp verify-tag --raw "refs/tags/$tag" 2>&1 | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" {print $3, $NF}')" \
        && [ "$signer" = "$NEW_KEY $NEW_KEY" ] || stay "This release is not signed by the key with the fingerprint you gave." "Don't use this download."
    [ -z "$(git -C "$PRIME_HOME" status --porcelain --untracked-files=no)" ] \
        || stay "Prime's own files were changed on this computer." "Put those changes aside first (nothing is thrown away): prime-update --set-aside"
    [ ! -e /var/lib/prime-linux/updates/recovery-trial ] || stay "Updates are paused until recovery is finished: Settings → Updates → Undo."
    ok "$tag is signed by the key you checked: $NEW_KEY"
    if [ $DRY = 1 ]; then info "A real run would install it on '$CHANNEL' and trust that release's key from then on. Nothing was changed."; exit 0; fi
    git -C "$PRIME_HOME" fetch --quiet --no-tags "$SRC" "+refs/tags/$tag:refs/tags/$tag" || stay "The release could not be copied."
    git -C "$PRIME_HOME" checkout --quiet -B "$CHANNEL" "refs/tags/$tag^{commit}" || {
        printf '\n  %s✗ The release was copied to this computer, but Prime could not switch to it. Fix what git says above, then run the same command again.%s\n' "$A" "$R" >&2; exit 1; }
    ok "$tag is installed on '$CHANNEL'. This computer now trusts the new release key."
    rm -rf "$ring"
    exec env PRIME_UPDATE_PHASE2=1 "$PRIME_HOME/layer/bin/prime-update" --prime
fi

# Only a signed release installs, and it lands on a channel whose updates are
# checked too (docs/RELEASE.md, "Signing"). A clone of main, of a feature branch or
# of an untagged commit follows unsigned code: refused unless a tester asks for it.
# A release tag checked out by itself (git clone --branch v…) goes on stable.
[ -e "$SRC/.git" ] || { echo "This folder has no release signature to check, so nothing was installed. Install from a git clone or the release bundle: docs/INSTALL.md" >&2; exit 1; }
CHANNEL="$(git -C "$SRC" symbolic-ref --short -q HEAD || true)"
if [ "$SRC" = "$PRIME_HOME" ] && [ -f "$HOME/.config/prime/install.conf" ]; then
    # a repair of the installed copy brings no new code: say what it follows, carry on
    case "$CHANNEL" in
        stable|stable-managed) ;;
        *) warn "This computer follows Prime's test channel (${CHANNEL:-no channel}): its updates aren't checked for a signature."
           info "To move to signed releases, install the newest one over it: docs/INSTALL.md" ;;
    esac
else
    # an installed copy on a signed channel decides with the key it already trusts, and
    # PRIME_RELEASE_KEYS can't replace that key: the hand move above does, or a tester
    # who deliberately switches the whole check off (PRIME_ALLOW_DEVELOPMENT=1)
    keys="${PRIME_RELEASE_KEYS:-$SRC/layer/system/release/release-keys.asc}"; trusted=0
    case "$(git -C "$PRIME_HOME" symbolic-ref --short -q HEAD 2>/dev/null || true)" in
        stable|stable-managed) keys="$PRIME_HOME/layer/system/release/release-keys.asc"; trusted=1 ;;
    esac
    signed=0; verdict="'$CHANNEL' is a development branch"
    case "$CHANNEL" in
        stable|stable-managed|"")
            verdict="$(PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS="$keys" \
                bash "$SRC/layer/bin/prime-release-verify" "$SRC" HEAD 2>&1)" && signed=1 ;;
    esac
    if [ $signed = 1 ]; then ok "Release $verdict"; CHANNEL="${CHANNEL:-stable}"
    else
        CHANNEL="${CHANNEL:-main}"
        warn "This is not a signed Prime release ($verdict)."
        if [ "${PRIME_ALLOW_DEVELOPMENT:-0}" = 1 ]; then warn "Installing it anyway (PRIME_ALLOW_DEVELOPMENT=1). Updates on '$CHANNEL' may be unsigned too."
        elif [ $DRY = 1 ]; then warn "A real install would stop here."
        else
            echo "    Nothing was installed. Install the signed release instead: docs/INSTALL.md" >&2
            if [ $trusted = 1 ] && [[ "$verdict" == *"this computer trusts" ]]; then
                echo "    If Prime has announced a new release key, move this computer to it by hand, once: \"Moving a computer to the new release key\" in docs/INSTALL.md on Prime's GitHub page." >&2
            else echo "    (Testers: PRIME_ALLOW_DEVELOPMENT=1 bash ${SRC/#$HOME/\~}/install.sh)" >&2; fi
            exit 1
        fi
    fi
fi

command -v pacman >/dev/null || { echo "Prime Linux needs CachyOS or Arch Linux (pacman not found)." >&2; exit 1; }
. "$SRC/layer/addons/_lib/detect.sh"

# a finished install is redone in full (that's an update/repair); an unfinished one resumes
RESUME=0
if [ $FRESH = 0 ] && [ -f "$PROGRESS" ] && ! grep -qx complete "$PROGRESS"; then
    RESUME=1
    prev="$(sed -n 's/^backup //p' "$PROGRESS" | tail -1)"; [ -n "$prev" ] && BACKUP="$prev"
fi
LOG=""
if [ $DRY = 0 ]; then
    mkdir -p "$STATE_DIR/logs"
    LOG="$STATE_DIR/logs/install-$STAMP.log"
    exec > >(tee -a "$LOG") 2>&1
    if [ $RESUME = 0 ]; then printf 'started %s\nbackup %s\n' "$STAMP" "$BACKUP" > "$PROGRESS"; fi
    if [ "$GRAPHICAL" = 1 ] && [ "$RESUME" = 0 ]; then printf "graphical %s\n" "$(git -C "$SRC" rev-parse HEAD)" >> "$PROGRESS"; fi
    printf '# %s install run (%s)\n' "$STAMP" "$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo unknown)" >> "$MANIFEST"
fi

printf '\n  %s%sPrime Linux%s installer\n' "$B" "$A" "$R"
[ $DRY = 1 ] && info "${B}Dry run${R}: this shows what would happen and changes nothing."
[ $RESUME = 1 ] && info "Picking up an unfinished install (steps already done are skipped — --fresh redoes them)."
[ -n "$LOG" ] && info "${D}Log: $LOG${R}"

. /etc/os-release 2>/dev/null || true
case "${ID:-}" in
    cachyos) ok "Base: CachyOS" ;;
    arch)    info "Base: Arch Linux — works, but CachyOS is what Prime Linux is tested on" ;;
    *)       warn "Base: ${PRETTY_NAME:-unknown} — only CachyOS and Arch are supported"
             [ "$GRAPHICAL" = 0 ] || die "This installer needs CachyOS."
             ask_yes "Carry on anyway?" || exit 1 ;;
esac

# which desktop(s) this CachyOS edition came with — they stay on the login screen
sessions="$(for f in /usr/share/wayland-sessions/*.desktop /usr/share/xsessions/*.desktop; do
                [ -e "$f" ] && basename "$f" .desktop; done | sort -u || true)"
have_desktops=()
grep -qE '^plasma' <<<"$sessions" && have_desktops+=("KDE Plasma")
grep -qE '^gnome' <<<"$sessions" && have_desktops+=("GNOME")
grep -qE '^cosmic' <<<"$sessions" && have_desktops+=("COSMIC")
grep -qE '^xfce' <<<"$sessions" && have_desktops+=("Xfce")
grep -qE '^cinnamon' <<<"$sessions" && have_desktops+=("Cinnamon")
grep -qE '^(budgie|lxqt|mate|i3|sway|niri|wayfire|qtile|bspwm|openbox|lxde)' <<<"$sessions" && have_desktops+=("$(grep -m1 -oE '^(budgie|lxqt|mate|i3|sway|niri|wayfire|qtile|bspwm|openbox|lxde)' <<<"$sessions")")
desk_list="$(printf '%s, ' "${have_desktops[@]}")"; desk_list="${desk_list%, }"
dm=""; [ -L /etc/systemd/system/display-manager.service ] && dm="$(basename "$(readlink -f /etc/systemd/system/display-manager.service)" .service)"
if [ ${#have_desktops[@]} -gt 0 ]; then
    ok "Desktop already here: $desk_list — it stays; pick it or Prime on the login screen"
elif grep -qE '^hyprland' <<<"$sessions" && [ -f "$HOME/.config/hypr/hyprland.conf" ]; then
    info "Hyprland is already set up (CachyOS Hyprland edition?) — your config is backed up, then replaced"
    grep -q prime-linux "$HOME/.config/hypr/hyprland.conf" 2>/dev/null \
        || info "(at the end Prime offers to bring your shortcuts, screens and bar items along — prime-import)"
else
    info "No desktop yet (CLI install) — Prime brings everything it needs"
fi
[ -n "$dm" ] && ok "Login screen: $dm" || info "Login screen: none yet — Prime will set one up (SDDM)"

if [ "$(findmnt -no FSTYPE / 2>/dev/null)" = btrfs ]; then ok "Disk: btrfs (system snapshots possible)"
else warn "Disk: not btrfs — system updates can't be rolled back from the boot menu"; fi

if [ "$DRY" = 0 ] && [ "$PKGS" = 1 ]; then
    bash "$SRC/layer/system/updates/prime-system-update" package-trust \
        || die "Setup stopped because Prime could not confirm trusted signatures for every software source. Check your software sources before retrying."
fi

# packages: what's missing decides whether we need internet and room
missing=()
BROWSER_PKG=""
if [ $PKGS = 1 ]; then
    mapfile -t missing < <(bash "$SRC/layer/bin/prime-missing-packages" "$SRC/os/arch/packages.txt")
    BROWSER_PKG="$(browser_pkg)"; [ -z "$BROWSER_PKG" ] || missing+=("$BROWSER_PKG")
fi
avail_root="$(df -k --output=avail / 2>/dev/null | tail -n 1 | tr -dc '0-9')"
avail_home="$(df -k --output=avail "$HOME" 2>/dev/null | tail -n 1 | tr -dc '0-9')"
free_root=$(( ${avail_root:-0} / 1024 ))
free_home=$(( ${avail_home:-0} / 1024 ))
need_root=$(( ${#missing[@]} > 0 ? 4096 : 200 ))
[ "$free_root" -ge "$need_root" ] || die "Not enough free disk space: ${free_root} MB free on /, Prime needs about $((need_root/1024+1)) GB. Free some space and run this again."
[ "$free_home" -ge 300 ] || die "Not enough free space in your home folder (${free_home} MB). Prime needs about 300 MB."
ok "Disk space: $((free_root/1024)) GB free"

online=1
curl -fsS --max-time 8 -o /dev/null https://cachyos.org 2>/dev/null \
  || curl -fsS --max-time 8 -o /dev/null https://archlinux.org 2>/dev/null || online=0
if [ $online = 1 ]; then ok "Internet: connected"
elif [ ${#missing[@]} -gt 0 ]; then die "No internet connection — Prime needs to download ${#missing[@]} packages. Connect (Wi-Fi: run 'nmtui') and run this again."
else warn "No internet — carrying on (everything needed is installed; window title bars will wait)"; fi

if [ ${#missing[@]} -gt 0 ] || [ $DRY = 0 ]; then
    command -v sudo >/dev/null || die "sudo is missing — install it as root first: pacman -S sudo"
fi
if [ -e /var/lib/pacman/db.lck ]; then
    if pgrep -x pacman >/dev/null || pgrep -f 'paru|yay|pamac|octopi' >/dev/null; then
        die "Another install or update is running. Let it finish, then run this again."
    fi
    die "pacman is locked (/var/lib/pacman/db.lck) but nothing is running — probably an interrupted update. Remove the lock with: sudo rm /var/lib/pacman/db.lck — then run this again."
fi

# ask for the password once, and keep sudo awake for the rest of the run
if [ $DRY = 0 ]; then
    info "Prime needs your password once (for packages and system settings)."
    sudo -v || die "sudo didn't accept the password."
    ( while kill -0 $$ 2>/dev/null; do command sudo -n true 2>/dev/null; sleep 50; done ) >/dev/null 2>&1 &
    KEEPALIVE=$!
    # A non-interactive sudo refresh may exit early. Cleanup must preserve the install status.
    trap 'kill "$KEEPALIVE" 2>/dev/null || true; if ! grep -qx complete "$PROGRESS" 2>/dev/null; then printf "\n  %sThe install stopped before the end.%s Run the same command again — it carries on from where it stopped.\n  Log: %s\n\n" "$A" "$R" "$LOG"; fi' EXIT
fi

# ── 1. packages ──────────────────────────────────────────────────────────────
step "Packages"
if skip_step 1; then info "done earlier"
elif [ $PKGS = 0 ]; then info "skipped (--no-packages)"; done_step 1
else
    if [ ${#missing[@]} -eq 0 ]; then ok "All of Prime's packages are already installed"
    else
        [ -z "$BROWSER_PKG" ] || info "No web browser on this computer: adding Firefox (Settings → Apps can change it later)"
        info "${#missing[@]} to install: ${missing[*]}"
        info "(this also brings the rest of the system up to date — a few minutes on a fresh install)"
        if [ $DRY = 0 ]; then
            # packages installed now are listed, so prime-uninstall --packages can take exactly these away
            sudo pacman -Syu --needed --noconfirm "${missing[@]}" \
                || die "Installing packages failed (see the messages above). Fix that, then run this again — it carries on from here."
            for p in "${missing[@]}"; do pacman -Qq "$p" >/dev/null 2>&1 && note "pkg $p"; done
        else run sudo pacman -Syu --needed --noconfirm "${missing[@]}"; fi
        ok "Packages installed"
    fi
    done_step 1
fi

# ── 2. put Prime Linux in place (~/.local/share/prime-linux) ─────────────────
step "Installing Prime Linux into ${PRIME_HOME/#$HOME/\~}"
if [ "$SRC" = "$PRIME_HOME" ]; then
    ok "Already running from there"
    # a release tag cloned straight to this place is on no branch yet
    [ -z "$CHANNEL" ] || git -C "$SRC" symbolic-ref -q HEAD >/dev/null || run git -C "$SRC" checkout --quiet -B "$CHANNEL"
else
    origin="$(git -C "$SRC" remote get-url origin 2>/dev/null || true)"
    commit="$(git -C "$SRC" rev-parse HEAD)"
    if [ -d "$PRIME_HOME/.git" ]; then
        info "Updating the existing copy"
        run git -C "$PRIME_HOME" fetch --quiet "$SRC" "$commit"
    else
        [ -e "$PRIME_HOME" ] && { run mv "$PRIME_HOME" "$PRIME_HOME.old-$STAMP"; warn "an old non-git copy was moved to $PRIME_HOME.old-$STAMP"; }
        run mkdir -p "$(dirname "$PRIME_HOME")"
        run git clone --quiet --no-checkout "$SRC" "$PRIME_HOME"
    fi
    run git -C "$PRIME_HOME" checkout --quiet -B "$CHANNEL" "$commit"
    # updates come from the published repo, not from wherever this ran
    [ -n "$origin" ] && run git -C "$PRIME_HOME" remote set-url origin "$origin"
    ok "Prime Linux $(git -C "$SRC" describe --tags --always 2>/dev/null)"
fi
# prime-update follows the branch's upstream; a branch made just now (an install that
# moves from main to stable, a release tag) has none until it is written down
if [ -n "$CHANNEL" ] && ! git -C "$PRIME_HOME" config "branch.$CHANNEL.merge" >/dev/null 2>&1; then
    run git -C "$PRIME_HOME" config "branch.$CHANNEL.remote" origin
    run git -C "$PRIME_HOME" config "branch.$CHANNEL.merge" "refs/heads/$CHANNEL"
fi
LAYER="$PRIME_HOME/layer"; [ $DRY = 1 ] && [ ! -d "$LAYER" ] && LAYER="$SRC/layer"
done_step 2

# ── 3. your config files (seeded once; existing ones backed up first) ────────
step "Your config files"
backup() {   # backup <path relative to ~/.config> — copy it into this install's backup
    local rel="$1"
    run mkdir -p "$BACKUP/$(dirname "$rel")"; run cp -a "$HOME/.config/$rel" "$BACKUP/$rel"
    grep -qxF "backup $BACKUP" "$MANIFEST" 2>/dev/null || note "backup $BACKUP"
    note "replaced $HOME/.config/$rel"
}
seed() {     # seed <file relative to ~/.config>
    local rel="$1" dst="$HOME/.config/$1" src="$SRC/layer/seed/$1"
    if [ -f "$dst" ] && grep -q 'prime-linux' "$dst" 2>/dev/null; then info "~/.config/$rel — already Prime's, kept"; return; fi
    if [ -e "$dst" ]; then backup "$rel"; info "~/.config/$rel — yours backed up, replaced"
    else note "created $dst"; info "~/.config/$rel — created"; fi
    run mkdir -p "$(dirname "$dst")"; run cp "$src" "$dst"
}
retire() {   # retire <file relative to ~/.config> — something from before Prime that would override Prime
    local rel="$1" dst="$HOME/.config/$1"
    [ -e "$dst" ] && ! grep -q 'prime-linux' "$dst" 2>/dev/null || return 0
    backup "$rel"; run rm -f "$dst"; info "~/.config/$rel — from your old setup, backed up and moved aside"
}
create() {   # create <path> <content> — only if it isn't there yet
    [ -e "$1" ] && return 0
    note "created $1"
    if [ $DRY = 1 ]; then printf '    %s[dry-run]%s create %s\n' "$D" "$R" "${1/#$HOME/\~}"
    else mkdir -p "$(dirname "$1")"; printf '%s' "$2" > "$1"; fi
}
gpu_hw_env() {   # gpu_hw_env "<lspci -nn display lines>" → the Hyprland env lines this GPU needs
    # By PCI vendor id: a name match finds "ati" in "Intel Corporation". With two
    # GPUs (a laptop's built-in graphics plus NVIDIA, or a desktop whose CPU graphics
    # is switched on) the one that drew the boot screen runs the desktop, so it
    # decides. NVIDIA's settings need NVIDIA's own driver: with nouveau they break
    # video and OpenGL. PRIME_PCI_ROOT / PRIME_NVIDIA_DRIVER: for tests.
    local d vendor=""
    for d in "${PRIME_PCI_ROOT:-/sys/bus/pci/devices}"/*; do
        [ "$(cat "$d/boot_vga" 2>/dev/null)" = 1 ] && vendor="$(cut -c3- "$d/vendor")" && break
    done
    [ -n "$vendor" ] || vendor="$(grep -oiE '\[(10de|1002|8086):' <<<"$1" | head -1 | tr -d '[:' || true)"
    case "${vendor,,}" in
        10de) if [ "${PRIME_NVIDIA_DRIVER:-$(pacman -Qq nvidia-utils >/dev/null 2>&1 && echo 1 || echo 0)}" = 1 ]; then
                  printf '%s\n' 'env = LIBVA_DRIVER_NAME,nvidia' 'env = __GLX_VENDOR_LIBRARY_NAME,nvidia' \
                      'env = NVD_BACKEND,direct' 'cursor {' '    no_hardware_cursors = true' '}'
              fi ;;
        1002) echo 'env = LIBVA_DRIVER_NAME,radeonsi' ;;
        8086) echo 'env = LIBVA_DRIVER_NAME,iHD' ;;
    esac
    return 0
}
addons_was_present=1
if skip_step 3; then info "done earlier"
else
    addons_was_present=0; [ -f "$HOME/.config/prime/addons" ] && addons_was_present=1
    seed hypr/hyprland.conf
    seed hypr/hyprland.lua      # Hyprland 0.57+ reads this; it loads hyprland.conf
    seed kitty/kitty.conf
    retire waybar/config.jsonc      # a bar config from another setup would replace Prime's bar
    retire waybar/sidebar.jsonc
    portal_src="$SRC/layer/default/xdg-desktop-portal/hyprland-portals.conf"
    portal_dst="$HOME/.config/xdg-desktop-portal/hyprland-portals.conf"
    if [ -f "$portal_src" ]; then
        if [ -e "$portal_dst" ] && ! cmp -s "$portal_src" "$portal_dst" 2>/dev/null; then
            backup xdg-desktop-portal/hyprland-portals.conf
        elif [ ! -e "$portal_dst" ]; then
            note "created $portal_dst"
        fi
        run mkdir -p "$(dirname "$portal_dst")"
        run cp "$portal_src" "$portal_dst"
    fi
    create "$HOME/.config/hypr/monitors.conf" $'# Screens — Menu → Settings → Displays rewrites this file.\n'
    create "$HOME/.config/hypr/addons.conf"   $'# managed by Prime Linux (prime-addon)\n'
    create "$HOME/.config/prime/addons"       $'# enabled add-ons, one per line — manage with: prime-addon\n'
    # the terminal greeting (fastfetch): P.R.I.M.E — only when there's no config of yours
    create "$HOME/.config/fastfetch/config.jsonc" "$(cat "$SRC/layer/seed/fastfetch/config.jsonc")"
    # the keyboard layout chosen when CachyOS was installed, so typing works from the first login
    layout="$(localectl status 2>/dev/null | sed -n 's/^ *X11 Layout: *//p' | tr -d ' ' || true)"
    create "$HOME/.config/hypr/keyboard.conf" "$(printf '# Keyboard layouts — written by Settings → Keyboard layout (prime-keyboard).\n# Switch between them with Super+Ctrl+Space. You can edit this file too.\ninput {\n    kb_layout = %s\n}\n' "${layout:-us}")"
    info "Keyboard: ${layout:-us}"

    # hardware.conf: what this machine's GPU needs for video decode
    gpu="$(lspci -nn 2>/dev/null | grep -iE 'vga|3d|display' || true)"
    hw="# Written by the Prime Linux installer for this machine ($(date +%F)). Safe to delete."$'\n'
    env_lines="$(gpu_hw_env "$gpu")"; [ -z "$env_lines" ] || hw+="$env_lines"$'\n'
    info "GPU: $(sed -E 's/^[^:]*: //' <<<"$gpu" | head -1 | cut -c1-70)"
    hwf="$HOME/.config/hypr/hardware.conf"
    if [ ! -e "$hwf" ]; then
        note "created $hwf"
        if [ $DRY = 1 ]; then printf '    %s[dry-run]%s write ~/.config/hypr/hardware.conf\n' "$D" "$R"; else printf '%s' "$hw" > "$hwf"; fi
    elif cmp -s <(printf '%s' "$hw" | tail -n +2) <(tail -n +2 "$hwf"); then
        info "~/.config/hypr/hardware.conf — unchanged, kept"
    else
        # never lost on a re-run: an edited copy of ours is set aside (prime-uninstall
        # doesn't restore it); a file of your own is backed up like any other
        if grep -q '^# Written by the Prime Linux installer' < <(head -1 "$hwf"); then
            run mkdir -p "$BACKUP/hypr"; run cp -a "$hwf" "$BACKUP/hypr/hardware.conf.edited-$STAMP"
            info "~/.config/hypr/hardware.conf — your edits saved to ${BACKUP/#$HOME/\~}/hypr/, refreshed"
        else backup hypr/hardware.conf; info "~/.config/hypr/hardware.conf — yours backed up, replaced"; fi
        if [ $DRY = 1 ]; then printf '    %s[dry-run]%s write ~/.config/hypr/hardware.conf\n' "$D" "$R"; else printf '%s' "$hw" > "$hwf"; fi
    fi
    done_step 3
fi

# ── 4. theme ─────────────────────────────────────────────────────────────────
step "Look and feel"
if skip_step 4; then info "done earlier"
else
    # remember the current look first, so prime-uninstall can put it back (it matters
    # when GNOME is installed too: it reads the same settings)
    if [ $DRY = 0 ] && command -v gsettings >/dev/null && ! grep -q '^gsetting ' "$MANIFEST" 2>/dev/null; then
        for k in gtk-theme color-scheme icon-theme cursor-theme font-name monospace-font-name accent-color; do
            v="$(gsettings get org.gnome.desktop.interface "$k" 2>/dev/null || true)"
            [ -n "$v" ] && note "gsetting org.gnome.desktop.interface $k $v"
        done
        v="$(gsettings get org.gnome.desktop.wm.preferences button-layout 2>/dev/null || true)"
        [ -n "$v" ] && note "gsetting org.gnome.desktop.wm.preferences button-layout $v"
    fi
    if [ $DRY = 0 ] && ! grep -q '^mime ' "$MANIFEST" 2>/dev/null; then
        old_dir="$(xdg-mime query default inode/directory 2>/dev/null || true)"
        note "mime inode/directory ${old_dir:--}"
    fi
    run "$LAYER/bin/prime-theme" --apply
    gs() { run gsettings set org.gnome.desktop.interface "$1" "$2" 2>/dev/null || true; }
    gs gtk-theme adw-gtk3-dark; gs color-scheme prefer-dark; gs icon-theme Papirus-Dark
    gs font-name 'Inter 10'; gs monospace-font-name 'JetBrainsMono Nerd Font 11'
    run gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:' 2>/dev/null || true
    # Blueman keeps running for pairing requests, without a second Bluetooth icon
    if [ $DRY = 1 ]; then info "[dry-run] hide Blueman's own tray icon (the bar shows Bluetooth)"
    else . "$LAYER/lib/blueman-tray.sh"; prime_blueman_tray_hide "$MANIFEST" >/dev/null; fi
    run "$LAYER/bin/prime-text-sync" 2>/dev/null || true
    run gsettings set org.cinnamon.desktop.default-applications.terminal exec kitty 2>/dev/null || true
    run xdg-mime default nemo.desktop inode/directory
    [ ${#have_desktops[@]} -gt 0 ] && info "(GTK apps in $desk_list may pick up the dark theme too — prime-uninstall puts it back)"
    ok "Dark theme, Papirus icons, Inter font, $(sed -n 's/^ACCENT=/accent #/p' "$HOME/.config/prime/theme.conf" 2>/dev/null)"
    done_step 4
fi

# ── 5. services, commands, app-list entries ──────────────────────────────────
step "Desktop services and commands"
if skip_step 5; then info "done earlier"
else
    run mkdir -p "$HOME/.config/systemd/user" "$HOME/.local/bin"
    for u in "$LAYER"/systemd/*; do
        u_name="$(basename "$u")"
        u_dst="$HOME/.config/systemd/user/$u_name"
        if [ -d "$u" ] && [ -d "$u_dst" ] && [ ! -L "$u_dst" ]; then
            for uf in "$u"/*; do
                [ -e "$uf" ] || continue
                run ln -sfn "$uf" "$u_dst/$(basename "$uf")"
            done
        else
            run ln -sfn "$u" "$u_dst"
        fi
    done
    # ~/.local/bin is not on a stock Arch PATH: put it on the session's PATH (the
    # desktop, everything it starts and every user service read environment.d)
    create "$HOME/.config/environment.d/60-prime-path.conf" $'# Prime Linux: its commands (prime-notify, prime-update, …) live here\nPATH=$HOME/.local/bin:${PATH}\n'
    run systemctl --user daemon-reload 2>/dev/null || info "(user services load at next login)"
    run systemctl --user set-environment PATH="$HOME/.local/bin:${PATH}" 2>/dev/null || true
    # GTK3 apps follow Text size (prime-text-sync.path), and the title-bar plugin is
    # rebuilt when Hyprland moves mid-session (prime-hyprpm-watch.timer, every 10 min)
    for u in prime-text-sync.path prime-hyprpm-watch.timer; do
        run systemctl --user enable --now "$u" 2>/dev/null || info "($u switches on at next login)"
    done
    for c in prime-update prime-uninstall prime-core prime-addon prime-theme prime-doctor prime-about prime-migrate prime-webapp prime-help \
             prime-security prime-update-policy prime-updates-settings prime-settings prime-welcome \
             prime-notify prime-text-sync prime-hyprpm-doctor prime-screen-reader \
             prime-control prime-switch prime-import; do
        run ln -sfn "$LAYER/bin/$c" "$HOME/.local/bin/$c"
    done
    ok "Commands: prime-update, prime-doctor, prime-addon, prime-theme, prime-webapp, prime-about, prime-notify, prime-uninstall"
    run mkdir -p "$HOME/.local/share/applications"
    for d in "$LAYER"/applications/*.desktop; do
        [ -f "$d" ] || continue
        run bash -c "sed 's|@LAYER@|$LAYER|g' '$d' > '$HOME/.local/share/applications/$(basename "$d")'"
    done
    run xdg-user-dirs-update
    run mkdir -p "$HOME/Pictures/Screenshots" "$HOME/Pictures/Wallpapers" "$HOME/Videos/Recordings"
    # the bar already shows the network; a second tray icon from nm-applet is noise
    if [ -e "$HOME/.config/autostart/nm-applet.desktop" ] && ! grep -q 'hidden by Prime' "$HOME/.config/autostart/nm-applet.desktop"; then
        backup autostart/nm-applet.desktop
    elif [ ! -e "$HOME/.config/autostart/nm-applet.desktop" ]; then note "created $HOME/.config/autostart/nm-applet.desktop"; fi
    run mkdir -p "$HOME/.config/autostart"
    run bash -c "printf '[Desktop Entry]\nType=Application\nName=nm-applet (hidden by Prime Linux)\nHidden=true\nOnlyShowIn=Hyprland;\n' > '$HOME/.config/autostart/nm-applet.desktop'"
    ok "Bar, dock, clipboard history, volume popups and battery warnings start with the desktop"
    done_step 5
fi

# ── 6. system pieces (sudo) ──────────────────────────────────────────────────
step "System settings (login screen, Bluetooth, printing, backups)"
enable_svc() {   # enable_svc <unit> <what it is> — enable a system service if it isn't already
    systemctl cat "$1" >/dev/null 2>&1 || return 0
    if systemctl is-enabled "$1" >/dev/null 2>&1; then ok "$2: on"; return 0; fi
    if [ $DRY = 1 ]; then run sudo systemctl enable "$1"; else sudo systemctl enable "$1" >/dev/null 2>&1 && note "service $1"; fi
    run sudo systemctl start "$1" 2>/dev/null || true
    ok "$2: switched on"
}
if skip_step 6; then info "done earlier"
else
    # nightly updates, snapshot-before-update, desktop-settings backup hook,
    # firewall + safe defaults — root-owned copies in /usr/local/lib/prime-linux
    if run sudo bash "$LAYER/system/install-system.sh" install --user "$(id -un)" --policy "${PRIME_UPDATE_POLICY:-auto}"; then
        note "system install-system.sh"
        if [ -e /var/lib/prime-linux/security-pending ]; then
            warn "Firewall setup is pending. Stay on a trusted network until you restart and run Check and fix."
        else
            ok "System update and security setup finished"
        fi
    else
        die "Automatic updates and security setup need another attempt. Keep this session open and retry setup."
    fi
    run "$LAYER/bin/prime-security" fix-permissions >/dev/null 2>&1 || true
    # the login screen's session list says "Prime" (it starts Hyprland through uwsm)
    sess_src="$LAYER/system/wayland-sessions/prime.desktop" sess=/usr/share/wayland-sessions/prime.desktop
    if [ -f "$sess_src" ] && ! cmp -s "$sess_src" "$sess"; then
        if run sudo install -Dm644 "$sess_src" "$sess"; then note "sysfile $sess"; ok "Login screen: offers Prime"
        else
            [ "$GRAPHICAL" = 0 ] || die "Prime could not be added to the login screen."
            warn "Couldn't add Prime to the login screen — pick Hyprland there instead (Update everything retries)"; fi
    fi
    if command -v flatpak >/dev/null; then
        # Even listing remotes can initialize Flatpak's user directories.
        if [ "$DRY" = 1 ]; then
            info "[dry-run] Check the Flathub remote and add it if online"
        elif grep -Fxq flathub < <(flatpak remotes --system --columns=name 2>/dev/null) ||
           { [ "$online" = 1 ] && run sudo flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo; }; then
            ok "App Store: Flathub configured"
        else
            warn "Flathub is unavailable. Run setup again when online to add it. Desktop setup will continue."
        fi
    fi
    if [ -z "$dm" ] && ! systemctl is-enabled display-manager.service >/dev/null 2>&1; then
        login_service=sddm
        seed_manager=""
        if ! pacman -Qq sddm >/dev/null 2>&1; then
            info "Installing a login screen (SDDM)"
            if run sudo pacman -S --needed --noconfirm sddm; then
                note "pkg sddm"
                seed_manager=sddm
                seed_owner=sddm
            elif [ ! -e /etc/prime/greeter.toml ] && [ ! -L /etc/prime/greeter.toml ] &&
                 [ ! -e /etc/systemd/system/greetd.service.d/prime.conf ] && [ ! -L /etc/systemd/system/greetd.service.d/prime.conf ] &&
                 [ ! -e /etc/greetd/config.toml ] && [ ! -L /etc/greetd/config.toml ] &&
                 ! pacman -Qq greetd >/dev/null 2>&1 && ! pacman -Qq sddm >/dev/null 2>&1; then
                # Some repo combinations cannot install SDDM's X server. Use a
                # separate Wayland greeter config on a machine with no existing DM.
                info "Trying a Wayland login screen instead (ReGreet)"
                new_login_pkgs=()
                for pkg in greetd greetd-regreet cage; do
                    pacman -Qq "$pkg" >/dev/null 2>&1 || new_login_pkgs+=("$pkg")
                done
                run sudo pacman -S --needed --noconfirm greetd greetd-regreet cage \
                    || die "No login screen was installed. Keep this session open and retry setup when the package issue is resolved."
                for pkg in "${new_login_pkgs[@]}"; do note "pkg $pkg"; done
                run sudo install -Dm644 "$LAYER/system/login/prime-greetd.toml" /etc/prime/greeter.toml
                run sudo install -Dm644 "$LAYER/system/login/prime-greetd.conf" /etc/systemd/system/greetd.service.d/prime.conf
                run sudo systemctl daemon-reload
                note "sysfile /etc/prime/greeter.toml"
                note "sysfile /etc/systemd/system/greetd.service.d/prime.conf"
                seed_manager=regreet
                seed_owner=greeter
                login_service=greetd
            else
                die "Login setup needs attention. Your existing login configuration was preserved."
            fi
        fi
        # New login managers only. Never replace another user's saved session.
        if [ -n "$seed_manager" ] && ! run sudo -u "$seed_owner" python3 -I - "$seed_manager" "$(id -un)" < "$LAYER/system/login/seed-session.py"; then
            warn "Select Prime in the session menu the first time you sign in."
        fi
        run sudo systemctl enable "$login_service.service" || die "The login screen could not be enabled. Keep this session open and retry setup."
        note "service $login_service.service"
        ok "Login screen: $login_service (starts at the next boot)"
    fi
    enable_svc bluetooth.service "Bluetooth"
    enable_svc cups.socket "Printing"
    if pacman -Qq power-profiles-daemon >/dev/null 2>&1; then enable_svc power-profiles-daemon.service "Power modes"; fi
    if [ "$DRY" = 0 ]; then
        cmp -s "$sess_src" "$sess" && command -v uwsm >/dev/null && command -v Hyprland >/dev/null \
            && systemctl is-enabled --quiet "${dm:-${login_service:-sddm}}.service" \
            || die "The Prime login option is not ready. Check the setup log and try again."
    fi
    if [ "$GRAPHICAL" = 1 ] && [ "$DRY" = 0 ]; then
        systemctl is-enabled --quiet prime-system-update.timer && systemctl is-active --quiet prime-system-update.timer \
            || die "Automatic update checks could not start. Check the setup log and try again."
    fi
    done_step 6
fi

# ── 7. window title bars (hyprpm builds hyprbars for this Hyprland) ──────────
step "Window title bars"
# Outside Hyprland the plugin manager can request a second password and
# then refuse to load the plugin. The login hook runs in the right session.
if skip_step 7; then info "done earlier"
elif [ $DRY = 1 ]; then info "[dry-run] hyprpm update   (the plugin itself is added at the first Hyprland login)"
elif [ $online = 0 ]; then warn "Skipped (no internet) — done at your first login instead"; done_step 7
else
    mkdir -p "$HOME/.cache"
    if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
        "$LAYER/bin/prime-titlebars" --rebuild >/dev/null 2>&1 && ok "Title bars ready" || warn "Title bars: not yet — retried at the next login"
    else
        info "Title bars will be prepared at your first Prime login."
    fi
    done_step 7
fi

# ── 8. finish ────────────────────────────────────────────────────────────────
step "Finishing"
# a new install already has the current layout: no migration needs to run for it;
# a re-run over an existing install runs any pending migrations instead
if [ -f "$HOME/.config/prime/install.conf" ]; then
    run "$LAYER/bin/prime-migrate" || warn "some one-time upgrade steps will retry later"
else
    run "$LAYER/bin/prime-migrate" --mark-all
fi
if [ $DRY = 0 ]; then
    mkdir -p "$HOME/.config/prime"
    printf 'INSTALLED=%s\nVERSION=%s\nBACKUP=%s\nMANIFEST=%s\n' "$(date +%F)" \
        "$(git -C "$PRIME_HOME" describe --tags --always 2>/dev/null)" "$BACKUP" "$MANIFEST" > "$HOME/.config/prime/install.conf"
    echo complete >> "$PROGRESS"
fi
ok "Done"

# ── your old desktop, brought along (optional, undoable) ─────────────────────
# A hand-built Hyprland setup was here before Prime: its settings file is in this
# install's backup. prime-import turns its shortcuts, screens, bar items and
# services into a personal add-on (docs/MIGRATING.md); prime-import --undo reverses it.
OLD_HYPR="$BACKUP/hypr/hyprland.conf"
if [ "$DRY" = 1 ] && [ -f "$HOME/.config/hypr/hyprland.conf" ] && ! grep -q prime-linux "$HOME/.config/hypr/hyprland.conf"; then
    info "Your own Hyprland setup was found. After installing, Prime would offer to bring it along:"
    "$SRC/layer/bin/prime-import" --dry-run 2>/dev/null | sed 's/^/      /' | head -60 || true
elif [ "$DRY" = 0 ] && [ -f "$OLD_HYPR" ] && ! grep -q prime-linux "$OLD_HYPR" \
        && [ ! -f "$STATE_DIR/import/last.json" ]; then
    echo
    info "You had your own Hyprland setup. Prime can bring it along as your own add-on:"
    info "your shortcuts, screens, bar items and background services (never your keys or passwords)."
    if [ "$YES" = 1 ] || ! { : </dev/tty; } 2>/dev/null; then     # automation, or nobody to ask
        info "To do it later:  prime-import --from ${BACKUP/#$HOME/\~}   (shows the plan first)"
    else
        "$LAYER/bin/prime-import" --dry-run --from "$BACKUP" | sed 's/^/      /' | head -60
        if ask_yes "Bring it along now? (everything is saved first; prime-import --undo reverses it)"; then
            "$LAYER/bin/prime-import" --apply --yes --from "$BACKUP" | sed 's/^/    /' \
                || warn "The import didn't finish — your settings are saved. Try again: prime-import --from ${BACKUP/#$HOME/\~}"
        else
            info "Skipped. Any time later:  prime-import --from ${BACKUP/#$HOME/\~}"
        fi
    fi
fi

# ── a personal add-on that is here but switched off ──────────────────────────
# The import above runs once (state/import/last.json), so on a REinstall it is
# skipped — correctly, the add-on already exists. But the add-on being switched
# on is recorded only in ~/.config/prime/addons, and a reinstall creates that
# file empty. The result was a desktop that came up as plain Prime with none of
# someone's shortcuts, bar items or services, while the add-on sat right there
# in addons.d — nothing was lost, so nothing looked wrong. Switch it back on.
if [ $DRY = 0 ] && [ "${addons_was_present:-0}" = 0 ]; then
    for a in "$HOME"/.config/prime/addons.d/*/addon.conf; do
        [ -f "$a" ] || continue
        # Portable actions can predate the desktop. Their presence alone
        # does not mean the user chose to add them to the Prime menu.
        [ ! -f "${a%/*}/portable.json" ] || continue
        n="$(basename "$(dirname "$a")")"
        grep -qxF "$n" "$HOME/.config/prime/addons" 2>/dev/null && continue
        info "Your own add-on '$n' is here but switched off — switching it back on"
        PRIME_NONINTERACTIVE=1 "$LAYER/bin/prime-addon" enable "$n" 2>&1 | sed 's/^/    /' \
            || warn "Couldn't switch '$n' on. Try prime-addon enable $(printf '%q' "$n")"
    done
fi

printf '\n  %s%sPrime Linux is installed.%s\n\n' "$B" "$A" "$R"
if [ -n "$dm" ]; then info "Log out, pick ${B}Prime${R} on the login screen ($dm: the session menu), and log in."
else info "Restart the computer, choose ${B}Prime${R} on the login screen, and log in."; fi
info "Then:  click the P logo (or Super+X) for the Start menu · Super+Space search · Super+/ every shortcut"
suggest_report
[ -d "$BACKUP" ] && info "Your previous settings are saved in ${BACKUP/#$HOME/\~}"
info "Changed your mind? prime-uninstall puts your settings back and removes Prime. Installed packages stay unless you add --packages."
echo

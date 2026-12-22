#!/usr/bin/env bash
# Prime Linux — fetches the signed stable release into ~/.local/share/prime-linux
# with git, then runs install.sh from there, passing its arguments on:
#
#   bash boot.sh --dry-run
#
# The documented way to install is docs/INSTALL.md: there you check the release
# signature against the published fingerprint before anything runs. This script
# itself is not signed, so don't pipe it from the internet into a shell.
#
# Settings (environment):
#   PRIME_REPO     where to get it   (default: the GitHub repo; a local path works)
#   PRIME_REF      branch            (default: stable, the signed releases; see docs/RELEASE.md)
#   PRIME_ALLOW_DEVELOPMENT=1         needed for any other branch: that code is unsigned
#
# Everything is inside main(), which runs on the last line: if the download is
# cut off half-way, bash has nothing to run instead of half a script.
set -euo pipefail

main() {
    local repo="${PRIME_REPO:-https://github.com/sean-morrissey/prime-linux.git}"
    local ref="${PRIME_REF:-${PRIME_BRANCH:-stable}}"
    local dest="$HOME/.local/share/prime-linux"
    local A=$'\e[38;2;248;113;113m' B=$'\e[1m' R=$'\e[0m'
    printf '\n  %s%sPrime Linux%s — getting the installer\n\n' "$B" "$A" "$R"

    [ "$(id -u)" -ne 0 ] || { echo "Run this as your normal user, not as root (no sudo in front)." >&2; exit 1; }
    command -v pacman >/dev/null || { echo "Prime Linux installs on CachyOS (or Arch Linux) — pacman wasn't found." >&2; exit 1; }
    case "$ref" in
        stable|stable-managed) ;;
        *) if [ "${PRIME_ALLOW_DEVELOPMENT:-0}" != 1 ]; then
               echo "'$ref' is not a signed release channel, so nothing was installed." >&2
               echo "Leave PRIME_REF out to get the signed stable release. (Testers: set PRIME_ALLOW_DEVELOPMENT=1.)" >&2
               exit 1
           fi
           echo "  ! '$ref' is a development branch: this code and its updates are unsigned." ;;
    esac
    if ! command -v git >/dev/null; then
        echo "  Installing git first (asks for your password)…"
        sudo pacman -S --needed --noconfirm git
    fi

    local tries=0 target
    if [ -d "$dest/.git" ]; then
        echo "  Updating the copy in ${dest/#$HOME/\~}"
        until git -C "$dest" fetch --quiet --tags origin "$ref" 2>/dev/null || git -C "$dest" fetch --quiet --tags "$repo" "$ref"; do
            tries=$((tries+1)); [ $tries -lt 3 ] || { echo "Couldn't download Prime Linux (is the internet up?)" >&2; exit 1; }
            sleep 3
        done
        target="$(git -C "$dest" rev-parse --verify FETCH_HEAD)"
        # the key already on this computer decides, before any of the new code is used
        if [ "${PRIME_ALLOW_DEVELOPMENT:-0}" != 1 ] \
           && ! PRIME_REQUIRE_SIGNED=1 bash "$dest/layer/bin/prime-release-verify" "$dest" "$target"; then
            echo "Prime couldn't verify this release. Nothing was changed." >&2
            exit 1
        fi
        # never back in time: a test copy can be newer than the newest release
        if [ "$(git -C "$dest" rev-parse HEAD)" != "$target" ] \
           && ! git -C "$dest" merge-base --is-ancestor HEAD "$target" 2>/dev/null \
           && [ "$(git -C "$dest" log -1 --format=%ct "$target")" -le "$(git -C "$dest" log -1 --format=%ct HEAD)" ]; then
            echo "  The copy on this computer is newer than '$ref', so it stays as it is until a newer release is out."
        else
            git -C "$dest" checkout --quiet --force -B "$ref" "$target"
            if ! git -C "$dest" config "branch.$ref.merge" >/dev/null; then
                git -C "$dest" config "branch.$ref.remote" origin
                git -C "$dest" config "branch.$ref.merge" "refs/heads/$ref"
            fi
        fi
    else
        if [ -e "$dest" ]; then mv "$dest" "$dest.old-$(date +%s)"; fi
        mkdir -p "$(dirname "$dest")"
        until git clone --quiet --branch "$ref" "$repo" "$dest"; do
            tries=$((tries+1)); rm -rf "$dest"
            if [ $tries -ge 3 ]; then
                echo "Couldn't download Prime Linux from $repo" >&2
                echo "  · not online yet? connect to Wi-Fi from the network icon near the clock, then try again" >&2
                echo "  · GitHub unreachable from here? try again in a minute" >&2
                exit 1
            fi
            sleep 3
        done
    fi

    # install.sh asks questions; with "curl | bash" our stdin is the script itself,
    # so questions go to the terminal. No terminal (automation): --yes.
    if [ -r /dev/tty ] && { : </dev/tty; } 2>/dev/null; then
        exec bash "$dest/install.sh" "$@" </dev/tty
    else
        exec bash "$dest/install.sh" --yes "$@"
    fi
}

main "$@"

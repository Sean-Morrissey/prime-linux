#!/usr/bin/env bash
# Exercise the actual exit handler with a refresh worker that has already exited.
set -eu
cd "$(dirname "$0")/.."
trap_line=$(grep -F "trap 'kill " install.sh)
for status in 0 17; do
    got=0
    bash -euc '
        PROGRESS=/dev/null; LOG=example; A= R=
        (exit 1) & KEEPALIVE=$!
        wait "$KEEPALIVE" || true
        eval "$1"
        exit "$2"
    ' _ "$trap_line" "$status" >/dev/null || got=$?
    [[ $got == "$status" ]] || { echo "  FAIL  returned $got instead of $status"; exit 1; }
    echo "  PASS  preserves status $status after early refresh exit"
done

# Flathub is optional when setup can proceed with installed packages.
store=$(sed -n '/^    if command -v flatpak /,/^    fi$/p' install.sh)
test -n "$store"
for mode in configured online offline unreachable preview; do
    output=$(bash -euc '
        mode=$1
        online=1
        if [[ $mode == offline ]]; then online=0; fi
        DRY=0
        if [[ $mode == preview ]]; then DRY=1; fi
        flatpak() { if [[ $mode == configured ]]; then echo flathub; fi; }
        info() { echo preview; }
        run() { echo attempted; [[ $mode == online ]]; }
        ok() { echo enabled; }
        warn() { echo pending; }
        eval "$2"
    ' _ "$mode" "$store")
    case "$mode" in
        preview) [[ $output == preview ]] ;;
        configured) [[ $output == enabled ]] ;;
        online) [[ $output == $'attempted\nenabled' ]] ;;
        offline) [[ $output == pending ]] ;;
        unreachable) [[ $output == $'attempted\npending' ]] ;;
    esac
    echo "  PASS  installer Flathub path $mode"
done

# Replay the login setup with no real package or systemd operations.
login=$(sed -n '/^    if \[ -z "\$dm" \] .*display-manager/,/^    fi$/p' install.sh)
test -n "$login"
for mode in primary alternate conflict disabled existing installed; do
    got=0
    output=$(bash -euc '
        dm=""; LAYER=layer
        [ "$1" != existing ] || dm=existing
        mode=$1
        info() { :; }
        note() { :; }
        ok() { echo "$*"; }
        die() { echo "$*"; exit 1; }
        systemctl() { return 1; }
        pacman() { [[ $mode == installed && "$*" == "-Qq sddm" ]]; }
        run() {
            case "$*" in
                *"-u greeter python3 -I - regreet "*) echo "seed session regreet" ;;
                *"-u sddm python3 -I - sddm "*) echo "seed session sddm" ;;
                *"pacman "*sddm) [ "$mode" = primary ] || [ "$mode" = disabled ] ;;
                *"pacman "*cage) [ "$mode" != conflict ] ;;
                *"systemctl enable "*) [ "$mode" != disabled ] ;;
                *) return 0 ;;
            esac
        }
        eval "$2"
    ' _ "$mode" "$(sed 's|/etc/|/dev/null/|g' <<<"$login")") || got=$?
    if [[ $mode == alternate ]]; then
        [[ "$output" == *"seed session regreet"* ]]
    elif [[ $mode == primary || $mode == disabled ]]; then
        [[ "$output" == *"seed session sddm"* ]]
    else
        [[ "$output" != *"seed session"* ]]
    fi
    case "$mode" in
        primary|installed) [[ $got == 0 && "$output" == *"Login screen: sddm"* ]] ;;
        alternate) [[ $got == 0 && "$output" == *"Login screen: greetd"* ]] ;;
        existing) [[ $got == 0 && -z "$output" ]] ;;
        *) [[ $got == 1 && "$output" != *"starts at the next boot"* ]] ;;
    esac
    echo "  PASS  installer login path $mode"
done

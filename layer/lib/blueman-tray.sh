# shellcheck shell=bash
# layer/lib/blueman-tray.sh — sourced, not run. One job: hide Blueman's own tray
# icon, which sits beside the bar's Bluetooth icon and does the same thing.
#
# The Blueman applet itself keeps running: it is what answers a device's pairing
# question when Settings is closed. Only its StatusIcon plugin is switched off, by
# adding '!StatusIcon' to org.blueman.general plugin-list (the rest of the list is
# kept). Used by the installer, a migration and prime-doctor.
#
#   prime_blueman_tray_hide [manifest]
#
# Prints one word: absent (Blueman isn't installed, or gsettings is off for a
# test), yours (the person switched the icon on themselves: left alone), hidden
# (already hidden), fixed (hidden now) or failed. With a manifest (default: the
# one named in ~/.config/prime/install.conf), the old value is noted there the
# first time, so prime-uninstall puts it back.
prime_blueman_tray_hide() {
    local manifest="${1:-}" cur new
    if [ -n "${PRIME_NO_GSETTINGS:-}" ] || ! command -v gsettings >/dev/null 2>&1; then
        echo absent; return 0
    fi
    cur="$(gsettings get org.blueman.general plugin-list 2>/dev/null)" || { echo absent; return 0; }
    case "$cur" in
        "['"*|"@as []"|"[]") ;;
        *) echo absent; return 0 ;;   # no such schema, or not a list of names
    esac
    case "$cur" in
        *"'!StatusIcon'"*) echo hidden; return 0 ;;
        *"'StatusIcon'"*)  echo yours;  return 0 ;;
    esac
    case "$cur" in
        "@as []"|"[]") new="['!StatusIcon']" ;;
        *) new="${cur%]}, '!StatusIcon']" ;;
    esac
    if [ -z "$manifest" ] && [ -f "$HOME/.config/prime/install.conf" ]; then
        manifest="$(sed -n 's/^MANIFEST=//p' "$HOME/.config/prime/install.conf" | tail -1)"
    fi
    if gsettings set org.blueman.general plugin-list "$new" 2>/dev/null; then
        if [ -n "$manifest" ] && [ -d "${manifest%/*}" ] \
                && ! grep -qs '^gsetting org.blueman.general plugin-list ' "$manifest"; then
            printf 'gsetting org.blueman.general plugin-list %s\n' "$cur" >> "$manifest" 2>/dev/null || true
        fi
        echo fixed
    else
        echo failed
    fi
}

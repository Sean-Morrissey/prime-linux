#!/usr/bin/env bash
# Preserve the previous desktop before switching to Hyprland's Lua configuration.
# The v2026.10.0 updater calls the new migrations but finishes in its old code.
set -eu
LAYER="${PRIME_LAYER:?}"
cfg="$HOME/.config/prime"
# Already using the new desktop, including its floating default.
if grep -qxF 1793297266.sh "$cfg/migrations"; then exit 0; fi
"$LAYER/bin/prime-desktop-backup" save before-desktop-upgrade >/dev/null || {
    echo "Couldn't save your desktop settings. Check free space and try again." >&2
    exit 1
}

# Tiled was the implicit choice in the last public release. Never replace
# an explicit layout, a symlink to a managed file or unreadable settings.
file="$cfg/settings.json"
if grep -qxF 'VERSION=v2026.10.0' "$cfg/install.conf" 2>/dev/null; then
    if [ -L "$file" ]; then
        echo "Keeping linked window settings." >&2
    elif [ ! -e "$file" ] || ! jq -e '.settings.window_layout != null' "$file" >/dev/null; then
        tmp="$(mktemp "$cfg/.settings.XXXXXX")"
        trap 'rm -f "$tmp"' EXIT
        if [ -e "$file" ]; then
            jq -es 'if length == 1 and (.[0] | type) == "object"
                    then .[0] | .settings.window_layout = "tidy"
                    else error("Cannot read window settings") end' "$file" > "$tmp"
        else
            printf '%s\n' '{"settings":{"window_layout":"tidy"}}' > "$tmp"
        fi
        mv "$tmp" "$file"
    fi
fi

# The old updater does not register new applications until the next update.
apps="$HOME/.local/share/applications"
mkdir -p "$apps"
entry="$apps/prime-timetable.desktop"
if [ ! -e "$entry" ] && [ ! -L "$entry" ]; then
    sed "s|@LAYER@|${LAYER//&/\\&}|g" "$LAYER/applications/prime-timetable.desktop" > "$entry"
fi

#!/usr/bin/env bash
# Put a real keyboard layout where the installer wrote "(unset)"
#
# On plain Arch localectl prints "(unset)" when no desktop layout was chosen, and the
# installer up to 2026.12.3-rc.8 wrote that into ~/.config/hypr/keyboard.conf. Hyprland
# then shows "Invalid keyboard layout passed" at every login. Only a value that can't be
# a layout at all is replaced; every other line stays. Safe to run twice.
KB="$HOME/.config/hypr/keyboard.conf"
[ -f "$KB" ] || exit 0
grep -qE '^[[:space:]]*kb_layout[[:space:]]*=[[:space:]]*(\(unset\)|n/a)?[[:space:]]*$' "$KB" || exit 0
layout="$("${PRIME_LAYER:?}/bin/prime-keyboard" detect)"
sed -i --follow-symlinks -E "s#^([[:space:]]*kb_layout[[:space:]]*=[[:space:]]*)(\(unset\)|n/a)?[[:space:]]*\$#\1$layout#" "$KB"
exit 0

#!/usr/bin/env bash
# Tidy away four retired commands and the "Default Apps" app-list entry (now in Settings → Apps).
# prime-calendar, prime-zoom (Super+Alt+= uses prime-window zoom), prime-new-file and
# prime-default-apps are gone from the layer. Only Prime's own leftovers go: a link
# in ~/.local/bin that points into this Prime, and the app-list entry the installer
# wrote. Anything else of the same name is yours and stays. Safe to run twice.
set -eu
layer="${PRIME_LAYER:?}"
for c in prime-calendar prime-zoom prime-new-file prime-default-apps; do
    l="$HOME/.local/bin/$c"
    [ -L "$l" ] || continue
    case "$(readlink "$l")" in "$layer"/bin/*|*/prime-linux/layer/bin/*) rm -f "$l" ;; esac
done
d="$HOME/.local/share/applications/prime-default-apps.desktop"
if [ -f "$d" ] && [ ! -L "$d" ] && grep -q 'prime-linux' "$d" \
        && grep -Eq '^Exec=.*/layer/bin/prime-default-apps$' "$d"; then
    rm -f "$d"
fi
exit 0

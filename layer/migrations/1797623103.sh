#!/usr/bin/env bash
# Report compositor locks on existing Prime-managed power timers at next login.
# Preserve timer values and skip overrides, symlinks and custom lock hooks.
set -eu
conf="$HOME/.config/hypr/hypridle.conf"
[ -f "$conf" ] && [ ! -L "$conf" ] || exit 0
[ "$(head -n1 "$conf")" = '# Prime Linux — idle timers managed from Settings → Power.' ] || exit 0
if grep -Eq '^[[:space:]]*on_(un)?lock_cmd[[:space:]]*=' "$conf"; then exit 0; fi
bin="${PRIME_LAYER:?}/bin"
grep -Fxq "    lock_cmd = pidof hyprlock || $bin/prime-lock" "$conf" || exit 0
tmp=$(mktemp "$conf.XXXXXX")
trap 'rm -f "$tmp"' EXIT
awk -v bin="$bin" '
    $0 == "    lock_cmd = pidof hyprlock || " bin "/prime-lock" {
        print
        print "    on_lock_cmd = " bin "/prime-session-hint locked true"
        print "    on_unlock_cmd = " bin "/prime-session-hint locked false"
        next
    }
    $0 == "    on-timeout = loginctl set-idle-hint true" {
        print "    on-timeout = " bin "/prime-session-hint idle true"
        next
    }
    $0 == "    on-resume  = loginctl set-idle-hint false" {
        print "    on-resume  = " bin "/prime-session-hint idle false"
        next
    }
    { print }
' "$conf" > "$tmp"
chmod --reference="$conf" "$tmp"
mv -- "$tmp" "$conf"

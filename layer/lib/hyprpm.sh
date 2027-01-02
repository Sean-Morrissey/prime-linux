# shellcheck shell=bash
# How Prime runs hyprpm, the plugin manager behind the window title bars (sourced by
# prime-titlebars, prime-hyprpm-doctor and prime-doctor). Nothing at login or on a
# timer may cost a password attempt, so hyprpm is never run any other way.
HYPRPM_SUDO="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/hyprpm-sudo")"
HYPRPM_CACHE="${PRIME_HYPRPM_CACHE:-/var/cache/hyprpm}/$(id -un)"
# there while the title bars wait for the password: the Hyprland they have to be built for
HYPRPM_NEED="${XDG_STATE_HOME:-$HOME/.local/state}/prime/titlebars-need-password"

hyprpm_quiet() { env PATH="$HYPRPM_SUDO:$PATH" hyprpm "$@"; }
# administrator rights without asking. -n stops before the password check, so this is
# not an attempt either.
hyprpm_can_build() { sudo -n true >/dev/null 2>&1; }
hyprpm_abi() { hyprctl version 2>/dev/null | sed -n 's/^Version ABI string: *//p' | head -1; }
# Something is built, and not for another Hyprland: only then can `list` and `reload`
# work, and they need no administrator rights.
hyprpm_built() {
    local built abi
    [ -d "$HYPRPM_CACHE/headersRoot" ] || return 1
    built="$(sed -n "s/^hash[[:space:]]*=[[:space:]]*['\"]\([^'\"]*\)['\"].*/\1/p" "$HYPRPM_CACHE/state.toml" 2>/dev/null | head -1)"
    abi="$(hyprpm_abi)"
    [ -z "$built" ] || [ -z "$abi" ] || [ "$built" = "$abi" ]
}
hyprpm_need_password() { hyprpm_abi > "$HYPRPM_NEED"; }

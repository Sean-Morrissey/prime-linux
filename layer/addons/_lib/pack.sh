# shellcheck shell=bash
# Shared helpers for Prime packs (sourced, not run). Not an add-on itself:
# prime-addon only lists folders that have an addon.conf.
#
#   . "$(dirname "$(readlink -f "$0")")/../../_lib/pack.sh"
#
# Gives: LAYER, PACK_STATE, say/note/warn, ask, notify, nonint, have,
#        ck_ok/ck_warn/ck_bad (check output), gpus, rc_add/rc_remove, bookmark_add/remove.

LAYER="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/../..")"
PACK_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/prime/packs"
# _ADDON_RO=1 (prime-addon detect/suggest, the installer's dry run): only read, write nothing
[ "${_ADDON_RO:-0}" = 1 ] || mkdir -p "$PACK_STATE" 2>/dev/null
USER="${USER:-$(id -un)}"

_A=$'\e[38;2;248;113;113m'; _D=$'\e[2m'; _B=$'\e[1m'; _R=$'\e[0m'; _G=$'\e[32m'; _Y=$'\e[33m'; _X=$'\e[31m'
[ -t 1 ] || { _A=""; _D=""; _B=""; _R=""; _G=""; _Y=""; _X=""; }
say()  { printf '    %s\n' "$*"; }
note() { printf '    %s%s%s\n' "$_D" "$*" "$_R"; }
warn() { printf '    %s!%s %s\n' "$_A" "$_R" "$*"; }
# Inside a Prime window (prime-panel sets PRIME_PANEL): rows in its line protocol,
# and sudo asks for the password in a Prime box (SUDO_ASKPASS) instead of a terminal.
if [ -n "${PRIME_PANEL:-}" ]; then
    say()  { printf '@note %s\n' "$*"; }
    note() { printf '@note %s\n' "$*"; }
    warn() { printf '@bad %s\n' "$*"; }
    sudo() { command sudo -A "$@"; }
fi
have() { command -v "$1" >/dev/null 2>&1; }
# In a Prime window there is no terminal, but a person is there: questions go to
# Prime pickers (prime-rofi) instead.
gui_ask() { [ -n "${PRIME_PANEL:-}" ] && [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] && [ -x "$LAYER/bin/prime-rofi" ]; }
nonint() { [ "${PRIME_NONINTERACTIVE:-0}" = 1 ] || { ! [ -t 0 ] && ! gui_ask; }; }

# ask "Question?" [default y|n] — yes/no; non-interactive answers the default
ask() {
    local q="$1" def="${2:-y}" a
    if nonint; then [ "$def" = y ]; return; fi
    if gui_ask; then
        a="$(printf 'Yes\nNo\n' | ROFI_HINT="Enter chooses  ·  Esc = $([ "$def" = y ] && echo Yes || echo No)" \
             "$LAYER/bin/prime-rofi" -dmenu -i -no-custom -p "$q" -theme spotlight 2>/dev/null)" || a=""
        a="${a:-$([ "$def" = y ] && echo Yes || echo No)}"; [ "$a" = Yes ]; return
    fi
    printf '    %s %s ' "$q" "$([ "$def" = y ] && echo '[Y/n]' || echo '[y/N]')"
    read -r a || a=""
    a="${a:-$def}"; [[ "$a" =~ ^[Yy] ]]
}

# ask_text "Question" [default] — a line of text (a Prime picker in a Prime window)
ask_text() {
    local q="$1" def="${2:-}" a=""
    if nonint; then printf '%s' "$def"; return; fi
    if gui_ask; then
        a="$(printf '%s' "$def" | sed '/^$/d' | ROFI_HINT="type, then Enter  ·  Esc cancels" \
             "$LAYER/bin/prime-rofi" -dmenu -p "$q" -theme spotlight 2>/dev/null)" || return 1
    else
        read -r -p "    $q${def:+ [$def]}: " a || return 1
    fi
    printf '%s' "${a:-$def}"
}

notify() { notify-send -a Prime -t "${2:-5000}" "${3:-Prime}" "$1" >/dev/null 2>&1 || true; }

# health-check lines, read by `prime-addon check`
ck_ok()   { printf 'ok\t%s\n' "$*"; }
ck_warn() { printf 'warn\t%s\n' "$*"; }
ck_bad()  { printf 'bad\t%s\n' "$*"; }

# gpus — prints the graphics vendors in this machine, one per line:
#   amd | intel | nvidia (proprietary driver installed) | nouveau (NVIDIA without it) | none
# PRIME_GPU="amd intel" overrides (tests, or a machine lspci can't see).
gpus() {
    if [ -n "${PRIME_GPU:-}" ]; then tr ' ,' '\n\n' <<<"$PRIME_GPU" | grep .; return; fi
    local l found=0
    l="$(lspci -nn 2>/dev/null | grep -iE 'vga|3d|display' || true)"
    if grep -qi nvidia <<<"$l"; then
        found=1
        if pacman -Qq nvidia-utils >/dev/null 2>&1; then echo nvidia; else echo nouveau; fi
    fi
    grep -qiE 'amd|ati |radeon' <<<"$l" && { echo amd; found=1; }
    grep -qi intel <<<"$l" && { echo intel; found=1; }
    [ $found = 1 ] || echo none
}

# addon_setting <addon> <key> <default> — the user's choice from
# `prime-core addon config` (~/.config/prime/addons.d/<addon>.settings.json),
# or the default when it isn't set or can't be read. Prints one line.
addon_setting() {
    local f="${PRIME_PERSONAL_ADDONS:-$HOME/.config/prime/addons.d}/$1.settings.json" v=""
    [ -f "$f" ] && have jq && v="$(jq -r --arg k "$2" 'if type == "object" and has($k) and (.[$k] | type) != "object" and (.[$k] | type) != "array" then .[$k] else empty end' "$f" 2>/dev/null | head -1)"
    printf '%s\n' "${v:-$3}"
}

# rc_add <file> <tag> <line> — add one line to a shell startup file, marked so
# rc_remove can take exactly that line out again. Never touches anything else.
rc_add() {
    local f="$1" tag="$2" line="$3"
    [ -f "$f" ] || return 0
    grep -q "# prime:$tag\$" "$f" && return 0
    printf '%s  # prime:%s\n' "$line" "$tag" >> "$f"
}
rc_remove() { [ -f "$1" ] && sed -i "/# prime:$2\$/d" "$1"; return 0; }

# a folder in the file manager's sidebar (GTK bookmarks: Nemo, file pickers)
bookmark_add() {
    local f="${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/bookmarks" uri="file://$1"
    mkdir -p "$(dirname "$f")"; touch "$f"
    grep -q "^$uri\( \|\$\)" "$f" || echo "$uri ${2:-$(basename "$1")}" >> "$f"
}
bookmark_remove() {
    local f="${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/bookmarks"
    [ -f "$f" ] && sed -i "\#^file://$1\( \|\$\)#d" "$f"; return 0
}

# refresh one custom waybar module (signal N) without restarting the bar
bar_signal() { pkill -RTMIN+"$1" -x waybar 2>/dev/null || true; }

# in_group <group> — is this user in it (in the account database, not just this login)?
in_group() { id -nG "$USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$1"; }

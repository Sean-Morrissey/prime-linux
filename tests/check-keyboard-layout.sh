#!/usr/bin/env bash
# tests/check-keyboard-layout.sh — the keyboard layout a new install starts with.
# Plain Arch has no desktop layout set and localectl prints "(unset)"; that text used to
# land in ~/.config/hypr/keyboard.conf, and the first screen was a red Hyprland error.
# Stand-in localectl, console keymap and layout list; a throwaway HOME.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/home"; export HOME="$T/home" PATH="$T/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE
printf '#!/bin/sh\nprintf "System Locale: LANG=C\\n    VC Keymap: (unset)\\n   X11 Layout: %%s\\n" "$(cat "%s/x11")"\n' "$T" > "$T/bin/localectl"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/pkill"; chmod +x "$T/bin"/*
export PRIME_XKB_LST="$T/base.lst" PRIME_VCONSOLE="$T/vconsole.conf" PRIME_KBD_MAP="$T/map"
printf '! model\n  pc105  Generic\n\n! layout\n  us  English (US)\n  de  German\n  gb  English (UK)\n  fr  French\n\n! variant\n  nodeadkeys  de: German\n' > "$T/base.lst"
printf '# consolelayout xlayout\nuk\tgb\tpc105\t-\nde-latin1\tde\tpc105\t-\nodd\tnosuch\tpc105\t-\n' > "$T/map"
KB="$HOME/.config/hypr/keyboard.conf"
is() { echo "$1" > "$T/x11"; printf '%s\n' "$2" > "$T/vconsole.conf"; got="$(bash "$L/bin/prime-keyboard" detect)"; echo "got: $got"; [ "$got" = "$3" ]; }

echo "== which layout the computer was set up with"
ck "a desktop layout that is set is used"           "is de KEYMAP=us de"
ck "… two of them too"                              "is us,de '' us,de"
ck "(unset), no console keymap: us"                 "is '(unset)' '' us"
ck "(unset), the console keymap stands for one"     "is '(unset)' KEYMAP=uk gb"
ck "… quoted, as some installers write it"          "is '(unset)' 'KEYMAP=\"de-latin1\"' de"
ck "… or has a layout's own name"                   "is '(unset)' KEYMAP=fr fr"
ck "n/a and nothing at all count as unset"          "is n/a KEYMAP=uk gb && is '' KEYMAP=uk gb"
ck "a name this computer has no layout for: unset"  "is klingon KEYMAP=uk gb && is '(unset)' KEYMAP=odd us && is '(unset)' KEYMAP=nodeadkeys us"
rm -f "$T/vconsole.conf"
ck "no console settings file at all: us"            "echo '(unset)' > '$T/x11'; [ \"\$(bash '$L/bin/prime-keyboard' detect)\" = us ]"

echo "== what the installer writes"
# the installer's own lines, run as they are
sed -n '/^create() {/,/^}/p; /^    layout="\$(/,/^    info "Keyboard/p' "$REPO/install.sh" > "$T/lines"
ck "found the installer's keyboard lines"           "grep -q 'keyboard.conf' '$T/lines' && grep -q '^create()' '$T/lines'"
installer() { rm -rf "$HOME/.config"; echo "$1" > "$T/x11"; echo "KEYMAP=$2" > "$T/vconsole.conf"; SRC="$REPO" DRY=0 D="" R="" bash -euo pipefail -c "note() { :; }; info() { :; }; $(cat "$T/lines")"; }
ck "(unset) never reaches the file"                 "installer '(unset)' '' && grep -qx '    kb_layout = us' '$KB' && ! grep -q unset '$KB'"
ck "the console's layout does"                      "installer '(unset)' uk && grep -qx '    kb_layout = gb' '$KB'"
ck "the file ends with a whole line"                "installer de '' && [ \"\$(tail -c1 '$KB' | od -An -tx1 | tr -d ' ')\" = 0a ] && [ \"\$(tail -1 '$KB')\" = '}' ]"

echo "== a computer that already has it"
mkdir -p "$(dirname "$KB")"; M="$L/migrations/1798865000.sh"
mig() { PRIME_LAYER="$L" bash -eu "$M"; }
broken() { printf '# mine\ninput {\n    kb_layout = %s\n    kb_options = caps:escape\n}' "$1" > "$KB"; }
echo '(unset)' > "$T/x11"; echo KEYMAP=uk > "$T/vconsole.conf"
broken '(unset)'
ck "Settings reads it as no choice, not as a layout" "[ \"\$(bash '$L/bin/prime-keyboard' current)\" = us ]"
mig
ck "the update puts a real layout there"            "grep -qx '    kb_layout = gb' '$KB'"
ck "… and keeps every other line"                   "grep -qx '# mine' '$KB' && grep -qx '    kb_options = caps:escape' '$KB'"
cp "$KB" "$T/once"; mig
ck "… twice is the same as once"                    "cmp '$KB' '$T/once'"
broken 'us,de'; cp "$KB" "$T/own"; mig
ck "a layout someone chose is never touched"        "cmp '$KB' '$T/own'"
broken 'mylayout'; cp "$KB" "$T/own"; mig
ck "… not even one this computer doesn't list"      "cmp '$KB' '$T/own'"
rm -f "$KB"
ck "no file: nothing to do"                         "mig && [ ! -e '$KB' ]"
ck "nothing else reads localectl's layout"          "! grep -rn 'X11 Layout' '$REPO/install.sh' '$L' | grep -v 'bin/prime-keyboard:'"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

#!/usr/bin/env bash
# Pack checks, run inside a fresh install (by packs-in-container.sh, or by hand in a
# throwaway account with PRIME_TEST_THROWAWAY_ACCOUNT=1; it refuses anywhere else). Enables every pack non-interactively, checks what each one
# adds, then disables it again and checks it's all gone.
#
#   PRIME_ADDON_PACKAGES=check (default) resolve packages + Flathub ids, install nothing
#   PRIME_ADDON_PACKAGES=install          really install everything (slow, many GB)
set -u

# Refuse to run in a real account (D65): enabling the packs rewrites the account's settings,
# and on 2026-12-17 it replaced the owner's git identity. Run it through
# tests/packs-in-container.sh, or declare a throwaway account with PRIME_TEST_THROWAWAY_ACCOUNT=1.
in_container() {
    local m; for m in ${PRIME_TEST_CONTAINER_MARKERS:-/.dockerenv /run/.containerenv}; do [ -e "$m" ] && return 0; done
    return 1
}
if ! in_container && [ "${PRIME_TEST_THROWAWAY_ACCOUNT:-0}" != 1 ]; then
    echo "check-packs.sh: refusing to run here — it changes this account's settings." >&2
    echo "  Run tests/packs-in-container.sh, or set PRIME_TEST_THROWAWAY_ACCOUNT=1 in a throwaway account." >&2
    exit 2
fi

# >>> git isolation (D65; tests/check-test-isolation.sh runs this block on its own)
# Every `git config --global` goes to a temp file, never ~/.gitconfig or ~/.config/git/config,
# even in a throwaway account. Inherited overrides are scrubbed so they can't redirect it.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_NAMESPACE GIT_CONFIG \
      GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT GIT_CONFIG_SYSTEM GIT_CONFIG_GLOBAL
for _v in $(compgen -e | grep -E '^GIT_CONFIG_(KEY|VALUE)_[0-9]+$'); do unset "$_v"; done; unset _v
PRIME_TEST_GIT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/prime-test-git.XXXXXX")" || exit 2
export PRIME_TEST_GIT_DIR GIT_CONFIG_GLOBAL="$PRIME_TEST_GIT_DIR/gitconfig" GIT_CONFIG_NOSYSTEM=1
: > "$GIT_CONFIG_GLOBAL"
trap 'rm -rf "$PRIME_TEST_GIT_DIR"' EXIT
trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
# <<< git isolation
P="$HOME/.local/share/prime-linux"; L="$P/layer"; A="$L/bin/prime-addon"; fail=0
export PRIME_NONINTERACTIVE=1 PRIME_GPU="${PRIME_GPU:-none}" PRIME_ADDON_PACKAGES="${PRIME_ADDON_PACKAGES:-check}"
export PRIME_GIT_NAME="Alex Example" PRIME_GIT_EMAIL="alex@example.com"
PACKS="gaming coding creator student"
LOGS="${TMPDIR:-/tmp}/prime-pack-logs"; mkdir -p "$LOGS"
ck() { if eval "$2" >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
hypr_entry() { local d="${1:-$HOME/.config/hypr}"; if [ -f "$d/hyprland.lua" ]; then echo "$d/hyprland.lua"; else echo "$d/hyprland.conf"; fi; }
sections() { "$L/bin/prime-menu" --list | cut -f1; }

echo "== pack files ($PRIME_ADDON_PACKAGES mode, GPU=$PRIME_GPU)"
for p in $PACKS; do
    d="$L/addons/$p"
    ck "$p: addon.conf is a pack"          "( . $d/addon.conf; [ \"\$KIND\" = pack ] && [ -n \"\$DESCRIPTION\" ] && [ -n \"\$TITLE\" ] )"
    ck "$p: JSON files parse"              "for f in $d/*.json; do jq -e . \$f; done"
    ck "$p: scripts parse"                 "for f in $d/bin/*; do bash -n \$f; done"
    ck "$p: every bind has a description"  "! grep -E '^bind' $d/hypr.conf | grep -vE '^bind[a-z]*d[a-z]* ='"
    ck "$p: shows in the Packs list"       "$A list | grep -E '^\s+\[off\]\s+$p '"
    ck "$p: info explains it"              "$A info $p | grep -q 'Packages for this computer'"
done
ck "coding: fish/zsh snippets parse"       "{ ! command -v fish || fish -n $L/addons/coding/shell/coding.fish; } && { ! command -v zsh || zsh -n $L/addons/coding/shell/coding.zsh; } && bash -n $L/addons/coding/shell/coding.bash"

echo "== enable each pack (non-interactive)"
for p in $PACKS; do
    ck "$p: enable"                        "$A enable $p > $LOGS/enable-$p.log 2>&1"
    ck "$p: enable again (idempotent)"     "$A enable $p > $LOGS/enable2-$p.log 2>&1 && [ \$(grep -cx $p ~/.config/prime/addons) = 1 ]"
    ck "$p: listed as on"                  "$A list | grep -E '^\s+\[on\]\s+$p '"
    ck "$p: shortcuts sourced"             "grep -q addons/$p/hypr.conf ~/.config/hypr/addons.conf"
    ck "$p: menu section appears"          "sections | grep -qx $p"
    ck "$p: health check runs"             "$A check $p | grep -qE '✓|!'"
    [ "$PRIME_ADDON_PACKAGES" = install ] && ck "$p: health check passes" "$A check $p > $LOGS/check-$p.log 2>&1"
done
[ $fail = 0 ] || { echo "-- enable logs:"; tail -n 15 "$LOGS"/enable-*.log; }

if [ "$PRIME_ADDON_PACKAGES" = check ]; then
    echo "== packages resolve for every kind of graphics card"
    for g in amd intel nvidia nouveau "intel nvidia"; do
        for p in gaming creator; do
            ck "$p with GPU '$g'"     "PRIME_GPU='$g' $A enable $p > $LOGS/gpu-$p.log 2>&1"
        done
    done
fi

echo "== all packs on together"
ck "Hyprland accepts the config with every pack"  "Hyprland --verify-config -c \$(hypr_entry)"
ck "menu: every row resolves"                     "$L/bin/prime-menu --check | tail -1 | grep -q 'every row resolves'"
# Modules can be inserted into a visible group, such as group/status.
pack_bar() {
    "$L/bin/prime-bar" --print top | jq -e '
        . as $cfg
        | def visible: map(if startswith("group/") then $cfg[.].modules[] else . end);
        (."modules-right" | visible | index("custom/perf")) and $cfg["custom/perf"].exec and
        (."modules-center" | visible | index("custom/focus")) and $cfg["custom/focus"].exec'
}
# A press can start a drag and release can finish it. The lock screen
# has its own shortcuts, separate from the desktop.
unique_binds() {
    awk -F '[=,]' '
        /^submap *=/ { submap = $2; gsub(/ /, "", submap); if (submap == "reset") submap = ""; next }
        /^bind[a-z]* *=/ {
            phase = ($1 ~ /r/ ? "release" : "press")
            key = toupper($2 "," $3)
            gsub(/[[:space:]]+/, "", key)
            if (seen[submap,phase,key]++) exit 1
        }
    ' "$@"
}
ck "top bar builds with pack modules"             "pack_bar"
ck "no shortcut is bound twice"                   'unique_binds "$L"/default/hypr/*.conf "$L"/addons/*/hypr.conf'
ck "a duplicate in the same submap fails"         "! printf 'bindd = SUPER, L, Lock, exec, a\nbind = super,l,exec,b\n' | unique_binds"
ck "pack .desktop entries installed, paths filled" "[ -f ~/.local/share/applications/prime-performance-mode.desktop ] && [ -f ~/.local/share/applications/prime-focus-mode.desktop ] && ! grep -q @LAYER@ ~/.local/share/applications/prime-*.desktop"

echo "== what each pack set up"
ck "gaming: FPS overlay config written, hidden by default" "grep -qx no_display ~/.config/MangoHud/MangoHud.conf"
ck "gaming: FPS overlay toggles"            "$L/addons/gaming/bin/prime-gaming hud on && [ \$($L/addons/gaming/bin/prime-gaming hud status) = on ] && $L/addons/gaming/bin/prime-gaming hud off && [ \$($L/addons/gaming/bin/prime-gaming hud status) = off ]"
ck "gaming: multilib switched on"           "pacman-conf --repo-list | grep -qx multilib"
ck "gaming: perf bar output is JSON"        "$L/addons/gaming/bin/prime-gaming perf bar | jq -e .text"
ck "coding: git identity from the interview" "[ \"\$(git config --global user.email)\" = alex@example.com ]"
ck "coding: git defaults set"               "[ \"\$(git config --global init.defaultBranch)\" = main ]"
ck "coding: ~/Projects + sidebar bookmark"  "[ -d ~/Projects ] && grep -q \"file://\$HOME/Projects\" ~/.config/gtk-3.0/bookmarks"
ck "coding: shell hook added exactly once"  "[ \$(grep -c '# prime:coding\$' ~/.bashrc) = 1 ]"
ck "coding: container sub-IDs"              "grep -q \"^\$(id -un):\" /etc/subuid"
ck "coding: new project made with git"      "$L/addons/coding/bin/prime-coding new 'My First App' && [ -d ~/Projects/my-first-app/.git ]"
ck "student: Study folders"                 "[ -d ~/Study/Notes ] && [ -d ~/Study/Reading ] && [ -d ~/Study/Assignments ] && [ -d ~/Study/Classes ]"
ck "student: opens local notes" "grep -q 'prime-student notes' $L/addons/student/hypr.conf && test -d ~/Study/Notes"
ck "student: focus bar hidden when off"     "[ \"\$($L/addons/student/bin/prime-student focus bar | jq -r .text)\" = '' ]"
ck "student: tutor explains it needs the AI add-on" "! $L/addons/student/bin/prime-student tutor hello"
ck "creator: hardware report runs"          "$L/addons/creator/bin/prime-creator hw; true"

echo "== disable each pack"
for p in $PACKS; do
    ck "$p: disable"                        "$A disable $p > $LOGS/disable-$p.log 2>&1"
    ck "$p: off in the list"                "$A list | grep -E '^\s+\[off\]\s+$p '"
    ck "$p: shortcuts gone"                 "! grep -q addons/$p/ ~/.config/hypr/addons.conf"
    ck "$p: menu section gone"              "! sections | grep -qx $p"
    ck "$p: disable again is harmless"      "$A disable $p"
done
ck "coding: shell hook removed"             "! grep -q '# prime:coding\$' ~/.bashrc"
ck "pack .desktop entries removed"          "[ ! -f ~/.local/share/applications/prime-performance-mode.desktop ] && [ ! -f ~/.local/share/applications/prime-focus-mode.desktop ]"
ck "Hyprland config still valid"            "Hyprland --verify-config -c \$(hypr_entry)"
[ "$PRIME_ADDON_PACKAGES" = install ] && ck "disable lists the apps that stay" "grep -q 'still on your computer' $LOGS/disable-gaming.log"
ck "no trace of the author's machine"       "! grep -rIhoE '/home/[a-z_][a-z0-9_-]*' $L/addons $L/bin/prime-addon | grep -vxF \"\$HOME\" | grep -q ."

echo; [ $fail = 0 ] && echo "ALL PACK CHECKS PASSED" || echo "$fail PACK CHECKS FAILED (logs: $LOGS)"; exit $fail

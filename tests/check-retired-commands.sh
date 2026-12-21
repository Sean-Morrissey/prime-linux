#!/usr/bin/env bash
# tests/check-retired-commands.sh — commands nothing opened any more are gone,
# and an existing install loses only Prime's own leftovers of them.
#
# Retired: prime-calendar, prime-zoom (Super+Alt+= / − / 0 and Settings use
# prime-window zoom), prime-new-file, prime-default-apps and its "Default Apps"
# app-list entry (Settings → Apps → Default apps does it; Settings' app-list entry
# answers "default" and "browser"), and Settings' unused BAR_ITEM_NAMES table.
# Kept on purpose: the side bar (sidebar.jsonc / sidebar.css / "side" in
# prime-bar), which prime-dock starts when the dock app isn't installed and
# add-ons fill through waybar-side.json.
#
# btop leaves the base package lists: nothing opens it (Activity is Prime's task
# manager). It is not uninstalled from existing machines.
#
# A throwaway HOME; the migration is the only thing run.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
GONE="prime-calendar prime-zoom prime-new-file prime-default-apps"
MIG="$(grep -l 'prime-default-apps' "$L"/migrations/*.sh 2>/dev/null | head -1)"

echo "== gone from the layer"
for c in $GONE; do
    ck "$c is gone"                                  "[ ! -e $L/bin/$c ]"
done
ck "the Default Apps app-list entry is gone"         "[ ! -e $L/applications/prime-default-apps.desktop ]"
ck "Settings' unused BAR_ITEM_NAMES is gone"         "! grep -q 'BAR_ITEM_NAMES' $L/bin/prime-system-settings"
ck "nothing still opens them (code, menus, keys, tests, tools)" \
   "cd $REPO && ! git grep -nE '(prime-calendar|prime-zoom|prime-new-file|prime-default-apps)([^-a-z]|\$)' -- layer tools tests install.sh boot.sh docs/USER-GUIDE.md docs/PACKS.md ':!layer/migrations' ':!tests/check-retired-commands.sh'"
ck "Settings is still found by 'default' and 'browser'" "grep -Eq '^Keywords=.*;default;.*browser;|^Keywords=.*;browser;.*default;' $L/applications/prime-settings.desktop"
ck "zoom keys still work through prime-window"       "grep -q 'prime-window zoom in' $L/default/hypr/bindings.conf && grep -q '^  zoom)' $L/bin/prime-window"

echo "== the side bar stays (the dock's fallback, add-ons' waybar-side.json)"
ck "prime-dock still falls back to it"               "grep -q 'prime-bar\" side' $L/bin/prime-dock && [ -f $L/default/waybar/sidebar.jsonc ] && [ -f $L/default/waybar/sidebar.css ]"
ck "add-ons may still use waybar-side.json"          "grep -q 'waybar-side.json' $L/bin/prime-addon"

echo "== btop: in the base install, opened by nothing (Activity is Prime's)"
for f in os/arch/packages.txt os/cachyos/archiso/packages_prime.x86_64; do
    ck "btop is not in $f"                            "! grep -qx 'btop' $REPO/$f"
done
ck "an old menu row running btop still opens Activity" "grep -q 'btop|htop|top) exec \"\$BIN/prime-activity\"' $L/bin/prime-float"

echo "== existing installs: the migration"
ck "a migration tidies the leftovers"                "[ -n '$MIG' ] && [ -f '$MIG' ]"
H="$T/home"; mkdir -p "$H/.local/bin" "$H/.local/share/applications" "$T/elsewhere"
PL="$H/.local/share/prime-linux/layer"; mkdir -p "$PL/bin"
mig() { HOME="$H" PRIME_LAYER="$PL" PRIME_HOME="${PL%/layer}" bash -eu "$MIG"; }
ln -s "$PL/bin/prime-zoom" "$H/.local/bin/prime-zoom"                   # Prime's (dangling now)
ln -s "$PL/bin/prime-calendar" "$H/.local/bin/prime-calendar"
echo '#!/bin/sh' > "$T/elsewhere/prime-new-file"; ln -s "$T/elsewhere/prime-new-file" "$H/.local/bin/prime-new-file"  # yours
echo '#!/bin/sh' > "$H/.local/bin/prime-default-apps"                    # yours, a real file
printf '[Desktop Entry]\nType=Application\nName=Default Apps\nExec=%s/bin/prime-default-apps\n' "$PL" > "$H/.local/share/applications/prime-default-apps.desktop"
ck "Prime's links in ~/.local/bin are removed"       "mig && [ ! -L $H/.local/bin/prime-zoom ] && [ ! -L $H/.local/bin/prime-calendar ]"
ck "a link of yours to somewhere else stays"          "[ -L $H/.local/bin/prime-new-file ]"
ck "a file of yours with the same name stays"         "[ -f $H/.local/bin/prime-default-apps ]"
ck "Prime's Default Apps entry is removed"           "[ ! -e $H/.local/share/applications/prime-default-apps.desktop ]"
printf '[Desktop Entry]\nType=Application\nName=My default apps\nExec=/opt/mine/default-apps\n' > "$H/.local/share/applications/prime-default-apps.desktop"
ck "an entry of yours with that name stays"           "mig && [ -f $H/.local/share/applications/prime-default-apps.desktop ]"
ck "safe to run twice"                                "mig && mig"
ck "a fresh account with none of it: succeeds"        "H=$T/empty; mkdir -p \$H; HOME=\$H PRIME_LAYER=$PL bash -eu '$MIG'"

echo
[ "$fail" -eq 0 ] && echo "ALL PASSED" || echo "$fail FAILED"
exit $((fail > 0))

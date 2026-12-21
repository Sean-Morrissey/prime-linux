#!/usr/bin/env bash
# shellcheck disable=SC2016  # the fake browsers expand $* and $LOG when they run
# Super+B and Super+Ctrl+B: the default browser, and the same browser in a private
# window. Fake browsers record how they were started; a throwaway HOME; nothing
# real is launched.
#   bash tests/check-browser.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0; pass=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/home/.local/share/applications" "$T/layerbin"
export HOME="$T/home" XDG_DATA_HOME="$T/home/.local/share" LOG="$T/log"
APPS="$XDG_DATA_HOME/applications"
for b in firefox chromium flatpak mystery-browser; do
    printf '#!/usr/bin/env bash\necho "%s $*" >> "$LOG"\n' "$b" > "$T/bin/$b"
done
printf '#!/usr/bin/env bash\necho "gtk-launch $*" >> "$LOG"\n' > "$T/bin/gtk-launch"
printf '#!/usr/bin/env bash\ncat "$HOME/default" 2>/dev/null\n' > "$T/bin/xdg-settings"
chmod +x "$T/bin"/*
cp "$L/bin/prime-browser" "$T/layerbin/"
printf '#!/usr/bin/env bash\necho "notify $*" >> "$LOG"\n' > "$T/layerbin/prime-notify"
chmod +x "$T/layerbin"/*
B="$T/layerbin/prime-browser"
P="$T/bin:/usr/bin:/bin"
go() { : > "$LOG"; PATH="$P" bash "$B" "$@" >/dev/null 2>&1; sleep 0.2; }

printf '[Desktop Entry]\nName=Firefox\nExec=/usr/bin/env firefox %%u\n[Desktop Action new-private-window]\nExec=firefox --private-window %%u\n' > "$APPS/firefox.desktop"
printf '[Desktop Entry]\nName=Chromium\nExec=flatpak run --branch=stable --command=chromium --file-forwarding org.chromium.Chromium @@u %%U @@\n' > "$APPS/org.chromium.Chromium.desktop"
printf '[Desktop Entry]\nName=Mystery\nExec=mystery-browser %%u\n' > "$APPS/mystery.desktop"

echo "== Super+B"
echo firefox.desktop > "$HOME/default"
go
ck "opens the default browser the normal way"     "grep -qx 'gtk-launch firefox.desktop' $LOG"

echo "== Super+Ctrl+B: a private window"
go --private
ck "Firefox: --private-window"                      "grep -qx 'firefox --private-window' $LOG"
ck "…from the desktop file's own command, not its action" "[ \$(wc -l < $LOG) = 1 ]"
go --private https://example.org
ck "an address is passed on after the switch"       "grep -qx 'firefox --private-window https://example.org' $LOG"
echo org.chromium.Chromium.desktop > "$HOME/default"
go --private
ck "Chromium (Flatpak): --incognito"                 "grep -q '^flatpak run .*org.chromium.Chromium --incognito\$' $LOG"
ck "…without Flatpak's file-forwarding markers"      "! grep -q '@@' $LOG"
echo mystery.desktop > "$HOME/default"
go --private
ck "unknown browser: a normal window"                "grep -qx 'gtk-launch mystery.desktop' $LOG"
ck "…and says why"                                   "grep -q 'notify .*No private window' $LOG"
rm -f "$HOME/default"
go --private
ck "no default set: the first browser found, private" "grep -qx 'firefox --private-window' $LOG"

echo "== wired into the desktop"
ck "Super+Ctrl+B opens a private window"   "grep -q 'SUPER CTRL, B, Private browser window, exec, \$bin/prime-browser --private' $L/default/hypr/bindings.conf"
ck "Super+B still opens the browser"       "grep -q 'SUPER, B, Web browser, exec, \$bin/prime-browser\$' $L/default/hypr/bindings.conf"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

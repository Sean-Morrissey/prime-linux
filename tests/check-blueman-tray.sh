#!/usr/bin/env bash
# tests/check-blueman-tray.sh — one Bluetooth icon, not two.
#
# Blueman's applet adds its own tray icon beside the bar's Bluetooth icon. The
# applet has to keep running (it answers a device's pairing question when Settings
# is closed), so only its StatusIcon plugin is switched off: '!StatusIcon' joins
# org.blueman.general plugin-list, the rest of the list is kept, and a person who
# switched the icon on themselves is left alone. The installer, a migration and
# the health check all do it through layer/lib/blueman-tray.sh.
#
# A fake gsettings on PATH keeps the list in a file; a throwaway HOME. Nothing
# touches the running desktop.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/home" "$T/run" "$T/fix"; chmod 700 "$T/run"

# no $FIX/blueman file = the Blueman schema isn't installed
cat > "$T/bin/gsettings" <<'F'
#!/usr/bin/env bash
case "$1 ${2:-} ${3:-}" in
  "get org.blueman.general plugin-list") [ -f "$FIX/blueman" ] || { echo "No such schema" >&2; exit 1; }; cat "$FIX/blueman" ;;
  "set org.blueman.general plugin-list") [ -f "$FIX/blueman" ] || exit 1; printf '%s\n' "$4" > "$FIX/blueman"; echo set >> "$FIX/sets" ;;
  "get "*) echo "'appmenu'" ;;
esac
exit 0
F
cat > "$T/bin/hyprctl" <<'F'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "version -j") echo '{"tag":"v0.56.2"}' ;;
  "version "*)  echo "Hyprland 0.56.2" ;;
  "plugin list") echo "Plugin hyprbars by Vaxry:" ;;
  "-j monitors"|"monitors -j") echo '[{"name":"DP-1","specialWorkspace":{"name":""}}]' ;;
esac
exit 0
F
printf '#!/usr/bin/env bash\ncase " $* " in *" is-active "*) exit 0 ;; *" --failed "*) ;; *" show "*) echo d ;; esac\nexit 0\n' > "$T/bin/systemctl"
printf '#!/usr/bin/env bash\necho "org.kde.StatusNotifierWatcher 1 waybar"\n' > "$T/bin/busctl"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/pgrep"
printf '#!/usr/bin/env bash\necho Inter\necho "JetBrainsMono Nerd Font"\n' > "$T/bin/fc-list"
for f in pacman findmnt; do printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/$f"; done
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/notify-send"
chmod +x "$T/bin"/*

export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" PATH="$T/bin:$PATH" FIX="$T/fix"
export XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
unset WAYLAND_DISPLAY DISPLAY PRIME_PANEL PRIME_NO_GSETTINGS
hide() { bash -c '. "$1/lib/blueman-tray.sh"; prime_blueman_tray_hide "${2:-}"' _ "$L" "${1:-}"; }
list() { cat "$FIX/blueman"; }
mig() { PRIME_LAYER="$L" PRIME_HOME="$REPO" bash -eu "$(grep -l 'blueman-tray.sh' "$L"/migrations/*.sh | head -1)"; }

echo "== the helper"
ck "the shared helper exists"                       "[ -f $L/lib/blueman-tray.sh ]"
printf "['AutoConnect', '!PowerManager']\n" > "$FIX/blueman"
ck "a list of your own: the icon is hidden"         "[ \"\$(hide)\" = fixed ] && list | grep -qF \"'!StatusIcon'\""
ck "…and the rest of the list is kept"              "list | grep -qxF \"['AutoConnect', '!PowerManager', '!StatusIcon']\""
ck "…and a second run changes nothing"              ": > $FIX/sets; [ \"\$(hide)\" = hidden ] && [ ! -s $FIX/sets ]"
printf '@as []\n' > "$FIX/blueman"
ck "the default empty list: just the one entry"     "hide >/dev/null; list | grep -qxF \"['!StatusIcon']\""
printf "['StatusIcon', 'AutoConnect']\n" > "$FIX/blueman"
ck "switched on by you: left alone"                 ": > $FIX/sets; [ \"\$(hide)\" = yours ] && [ ! -s $FIX/sets ] && list | grep -qxF \"['StatusIcon', 'AutoConnect']\""
rm -f "$FIX/blueman"
ck "Blueman not installed: nothing at all"          ": > $FIX/sets; [ \"\$(hide)\" = absent ] && [ ! -s $FIX/sets ]"
printf "['AutoConnect']\n" > "$FIX/blueman"
ck "PRIME_NO_GSETTINGS (tests): nothing at all"     ": > $FIX/sets; [ \"\$(PRIME_NO_GSETTINGS=1 hide)\" = absent ] && [ ! -s $FIX/sets ]"

echo "== uninstall can put it back"
printf 'gsetting org.gnome.desktop.interface gtk-theme %s\n' "'Adwaita'" > "$T/manifest"
printf "['AutoConnect']\n" > "$FIX/blueman"
ck "the old list is noted for prime-uninstall"      "hide $T/manifest >/dev/null; grep -qxF \"gsetting org.blueman.general plugin-list ['AutoConnect']\" $T/manifest"
printf "['AutoConnect']\n" > "$FIX/blueman"
ck "…only the first time"                           "hide $T/manifest >/dev/null; [ \"\$(grep -c 'org.blueman.general' $T/manifest)\" = 1 ]"

echo "== existing installs: the migration"
ck "a migration uses the helper"                    "grep -lq 'blueman-tray.sh' $L/migrations/*.sh"
mkdir -p "$HOME/.config/prime"; : > "$T/m2"; printf 'MANIFEST=%s\n' "$T/m2" > "$HOME/.config/prime/install.conf"
printf "['AutoConnect']\n" > "$FIX/blueman"
ck "it hides the icon, keeps the list"              "mig && list | grep -qxF \"['AutoConnect', '!StatusIcon']\""
ck "…notes the old value in this install's manifest" "grep -qxF \"gsetting org.blueman.general plugin-list ['AutoConnect']\" $T/m2"
ck "…and is safe to run twice"                      "mig && list | grep -qxF \"['AutoConnect', '!StatusIcon']\""
rm -f "$FIX/blueman"
ck "no Blueman (a container): still succeeds"       "mig"
printf "['StatusIcon']\n" > "$FIX/blueman"
ck "your own choice survives it"                    "mig && list | grep -qxF \"['StatusIcon']\""

echo "== fresh installs: the installer's look-and-feel step"
ck "install.sh hides it in step 4"                  "sed -n '/^# ── 4\\. theme/,/^# ── 5\\./p' $REPO/install.sh | grep -q 'prime_blueman_tray_hide \"\$MANIFEST\"'"
ck "…and says so in a dry run"                      "sed -n '/^# ── 4\\. theme/,/^# ── 5\\./p' $REPO/install.sh | grep -q 'dry-run.*Blueman'"

echo "== the health check repairs it"
export HYPRLAND_INSTANCE_SIGNATURE=test PRIME_DOCTOR_FORCE=1 PRIME_NO_PANEL=1 PRIME_NO_LIVE=1
doc() { timeout 60 bash "$L/bin/prime-doctor" 2>&1; }
printf "['AutoConnect']\n" > "$FIX/blueman"
ck "a second icon is hidden, in plain words"        "doc | grep -q 'Hid a second Bluetooth icon'"
ck "…and the next check says all is well"           "doc | grep -q 'One Bluetooth icon, on the bar'"
printf "['StatusIcon']\n" > "$FIX/blueman"
ck "your own choice: no repair, no complaint"       "out=\$(doc); ! grep -q 'Bluetooth icon' <<<\"\$out\" && list | grep -qxF \"['StatusIcon']\""

echo
[ "$fail" -eq 0 ] && echo "ALL PASSED" || echo "$fail FAILED"
exit $((fail > 0))

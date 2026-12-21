#!/usr/bin/env bash
# shellcheck disable=SC2016  # the fakes expand $* and $LOG when they run
# Prime's app shortcuts (Super+M music, Super+N notes, Super+Shift+D chat,
# Super+Ctrl+M email, Super+Ctrl+C calculator): each opens the person's own app of
# that kind, the one chosen in Settings first. Fake desktop files in a throwaway
# HOME; nothing real is launched.
#   bash tests/check-open-app.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0; pass=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$T/home" "$T/sys/applications" "$T/layer/bin" "$T/layer/lib" "$T/run"
export HOME="$T/home" XDG_DATA_HOME="$T/home/.local/share" XDG_DATA_DIRS="$T/sys" XDG_CONFIG_HOME="$T/home/.config"
export XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache" XDG_RUNTIME_DIR="$T/run" LOG="$T/log"
APPS="$T/sys/applications"; mkdir -p "$XDG_DATA_HOME/applications"
printf '#!/usr/bin/env bash\necho "launch $*" >> "$LOG"\n' > "$T/bin/gtk-launch"
printf '#!/usr/bin/env bash\ncat "$HOME/mailto" 2>/dev/null\n' > "$T/bin/xdg-mime"
chmod +x "$T/bin"/*
cp "$L/bin/prime-open-app" "$T/layer/bin/"; cp "$L/lib/prime_apps.py" "$T/layer/lib/"
printf '#!/usr/bin/env bash\necho "notify $*" >> "$LOG"\n' > "$T/layer/bin/prime-notify"; chmod +x "$T/layer/bin"/*
app() {   # app ID NAME CATEGORIES [extra line]
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nCategories=%s\n%s\n' "$2" "${1%.desktop}" "$3" "${4:-}" > "$APPS/$1"
}
O() { : > "$LOG"; PATH="$T/bin:/usr/bin:/bin" python3 -B "$T/layer/bin/prime-open-app" "$@" >/dev/null 2>&1; local rc=$?; sleep 0.3; return $rc; }
W() { PATH="$T/bin:/usr/bin:/bin" python3 -B "$T/layer/bin/prime-open-app" --which "$1" 2>/dev/null; }

app rhythmbox.desktop "Rhythmbox" "GNOME;GTK;AudioVideo;Audio;Music;Player;"
app spotify-launcher.desktop "Spotify" "Audio;Music;Player;AudioVideo;"
app vlc.desktop "VLC" "AudioVideo;Player;Recorder;"
app aaa-music.desktop "Aaa Hidden Music" "Music;" "NoDisplay=true"
app org.gnome.TextEditor.desktop "Text Editor" "GNOME;GTK;Utility;TextEditor;"
app org.gnome.Calculator.desktop "Calculator" "GNOME;GTK;Utility;Calculator;"
app thunderbird.desktop "Thunderbird" "Network;Email;"
app firefox.desktop "Firefox" "Network;WebBrowser;"

echo "== which app each shortcut opens"
ck "music: a streaming app before a local player"  "[ \"\$(W music)\" = spotify-launcher.desktop ]"
ck "…a video player is not a music app"            "PATH=$T/bin:/usr/bin python3 -c 'import sys; sys.path.insert(0,\"$T/layer/lib\"); import prime_apps; sys.exit(\"vlc.desktop\" in prime_apps.choices(\"music\"))'"
ck "…an app hidden from the menu is never picked"  "PATH=$T/bin:/usr/bin python3 -c 'import sys; sys.path.insert(0,\"$T/layer/lib\"); import prime_apps; sys.exit(\"aaa-music.desktop\" in prime_apps.choices(\"music\"))'"
rm "$APPS/spotify-launcher.desktop"
ck "…without it, the local player"                 "[ \"\$(W music)\" = rhythmbox.desktop ]"
ck "notes: the text editor"                        "[ \"\$(W notes)\" = org.gnome.TextEditor.desktop ]"
app obsidian.desktop "Obsidian" "Office;"
ck "…Obsidian when it is installed"                "[ \"\$(W notes)\" = obsidian.desktop ]"
ck "calculator"                                    "[ \"\$(W calculator)\" = org.gnome.Calculator.desktop ]"
ck "email: an email app"                           "[ \"\$(W mail)\" = thunderbird.desktop ]"
echo firefox.desktop > "$HOME/mailto"
ck "…but the default email app wins (webmail too)" "[ \"\$(W mail)\" = firefox.desktop ]"
ck "chat: nothing installed, says so"              "! W chat"
cp "$APPS/rhythmbox.desktop" "$XDG_DATA_HOME/applications/rhythmbox.desktop"
sed -i 's/^Name=.*/Name=My Rhythmbox/' "$XDG_DATA_HOME/applications/rhythmbox.desktop"
ck "a user's own desktop file hides the system one" "PATH=$T/bin:/usr/bin python3 -c 'import sys; sys.path.insert(0,\"$T/layer/lib\"); import prime_apps; assert prime_apps.installed()[\"rhythmbox.desktop\"][\"name\"] == \"My Rhythmbox\"'"

echo "== chosen in Settings"
app strawberry.desktop "Strawberry" "Audio;Music;Player;"
PATH="$T/bin:/usr/bin" python3 -c "import sys; sys.path.insert(0,'$T/layer/lib'); import prime_apps; prime_apps.choose('music','strawberry.desktop')"
ck "the chosen app wins"                           "[ \"\$(W music)\" = strawberry.desktop ]"
ck "…saved in Prime's own file"                    "grep -q strawberry $XDG_CONFIG_HOME/prime/shortcut-apps.json"
rm "$APPS/strawberry.desktop"
ck "chosen app removed: back to automatic"         "[ \"\$(W music)\" = rhythmbox.desktop ]"
PATH="$T/bin:/usr/bin" python3 -c "import sys; sys.path.insert(0,'$T/layer/lib'); import prime_apps; prime_apps.choose('music','')"
ck "Automatic clears the choice"                   "! grep -q music $XDG_CONFIG_HOME/prime/shortcut-apps.json"

echo "== pressing the shortcut"
O music
ck "opens the app"                                 "grep -qx 'launch rhythmbox.desktop' $LOG"
O chat
ck "nothing installed: offers the App Store"       "grep -q 'notify -t No chat app yet .*gnome-software' $LOG && ! grep -q launch $LOG"
ck "an unknown kind: usage, exit 2"                "O games; [ \$? -eq 2 ]"

echo "== wired into the desktop"
for pair in "SUPER, M,:music" "SUPER, N,:notes" "SUPER SHIFT, D,:chat" "SUPER CTRL, M,:mail" "SUPER CTRL, C,:calculator"; do
    ck "${pair%%:*} opens ${pair##*:}" "grep -q '^bindd = ${pair%%:*} .*prime-open-app ${pair##*:}\$' $L/default/hypr/bindings.conf"
done
ck "Settings → Apps lists the shortcut apps"       "grep -q 'Shortcut apps' $L/bin/prime-system-settings"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

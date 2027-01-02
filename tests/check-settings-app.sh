#!/usr/bin/env bash
# tests/check-settings-app.sh — Settings (prime-system-settings): every page builds,
# every Prime tool it opens exists, the mouse/keyboard/touchpad settings land in the
# Prime block of hyprland.conf (and bad values are refused), a settings file that can't
# be read is never written over (and Settings asks what to do), the password change
# never puts a password on a command line, and the menus lead to it. Throwaway HOME.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; fail=0
APP="$REPO/layer/bin/prime-system-settings"
# shellcheck source=cleanup.sh
. "$REPO/tests/cleanup.sh"
T="$(mktemp -d)"; trap 'chmod -R u+rwX "$T" 2>/dev/null; remove_test_dir "$T"' EXIT
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }

# ── what it opens exists ────────────────────────────────────────────────────
missing=""
for c in $(grep -oE '"prime-[a-z-]+"' "$APP" | tr -d '"' | sort -u); do
    case "$c" in prime-gaming|prime-ai-setup) continue ;; esac   # pack tools, checked below
    [ -x "$REPO/layer/bin/$c" ] || missing="$missing $c"
done
ck "every Prime tool Settings opens is in layer/bin${missing:+ (missing:$missing)}" "[ -z '$missing' ]"
ck "the pack tools it uses are in their packs" \
   "[ -x '$REPO/layer/addons/gaming/bin/prime-gaming' ] && { [ ! -d '$REPO/layer/addons/ai' ] || [ -x '$REPO/layer/addons/ai/bin/prime-ai-setup' ]; }"   # the AI pack is optional
ck "lists the Settings pages with search words" \
   "[ \$(python3 '$APP' --list-pages | awk -F'\t' 'NF==3 && \$3!=\"\"' | wc -l) -ge 22 ]"
ck "an unknown page is refused, not opened blank" "! python3 '$APP' --page nope"
ck "mouse, keyboard, processor, graphics, storage, gaming and AI pages exist" \
   "for p in mouse keyboard processor graphics storage gaming assistant display sound network dock; do python3 '$APP' --list-pages | grep -q \"^\$p	\" || exit 1; done"

# ── the settings toolbox behind the Mouse & Keyboard pages ─────────────────
H="$T/home"; mkdir -p "$H/.config/hypr" "$T/run"; chmod 700 "$T/run"; : > "$H/.config/hypr/hyprland.conf"
xdg_run() {
    env HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$H/.local/state" \
        XDG_CACHE_HOME="$H/.cache" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$T/run" \
        PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 "$@"
}
run() { xdg_run "$REPO/layer/bin/prime-settings" run change_setting "{\"setting\":\"$1\",\"value\":$2}"; }
dock_args() { xdg_run "$REPO/layer/bin/prime-dock" --args | xargs; }
dock_change() {
    run dock_position '"right"' && run dock_mode '"always"' && run dock_size '"large"' &&
        dock_args | grep -q -- '-x -p right -i 56 -mr 8 '
}
ck "the dock uses the size, visibility and edge chosen in Settings" dock_change
ck "invalid dock positions are refused" 'run dock_position "\"somewhere\"" | jq -e ".ok == false"'
ck "undo restores only the previous size" 'xdg_run "$REPO/layer/bin/prime-settings" undo && dock_args | grep -q -- "-x -p right -i 44 "'
dock_reset() {
    xdg_run "$REPO/layer/bin/prime-settings" run reset_settings '{"section":"dock"}' &&
        dock_args | grep -q -- '-d -hd 0 -p bottom -i 44 -mb 0 '
}
ck "reset restores the default dock" dock_reset
run mouse_speed '"-0.3"' >/dev/null
run left_handed '"on"' >/dev/null
run tap_to_click '"off"' >/dev/null
run key_repeat_rate 40 >/dev/null
run key_repeat_delay 300 >/dev/null
C="$H/.config/hypr/hyprland.conf"
ck "pointer speed lands in the Prime block"   "grep -q 'sensitivity = -0.30' '$C'"
ck "left-handed lands in the Prime block"     "grep -q 'left_handed = true' '$C'"
ck "tap to click off lands in the touchpad block" "grep -q 'tap-to-click = false' '$C'"
ck "key repeat rate and delay land"           "grep -q 'repeat_rate = 40' '$C' && grep -q 'repeat_delay = 300' '$C'"
ck "a pointer speed outside -1…1 is refused"  "run mouse_speed '\"5\"' | grep -q '\"ok\": *false'"
ck "a repeat rate of 500 is refused"          "run key_repeat_rate 500 | grep -q '\"ok\": *false'"

# ── window layout: Tidy (tiled, the default) or Free (float), switched and undone ─
TH="$H/.config/prime/theme/hyprland.conf"
HOME="$H" xdg_run "$REPO/layer/bin/prime-theme" --apply >/dev/null 2>&1
ck "new windows sit side by side by default (Tidy)"      "! grep -q 'float on, match:class \.\*' '$TH'"
run window_layout '"free"' >/dev/null
ck "Free: every new window floats"                        "grep -q '^windowrule = float on, match:class \.\*' '$TH'"
xdg_run "$REPO/layer/bin/prime-settings" undo >/dev/null
ck "undo brings Tidy back"                                "! grep -q 'float on, match:class \.\*' '$TH'"
ck "a layout that isn't free or tidy is refused"         "run window_layout '\"sideways\"' | grep -q '\"ok\": *false'"
ck "windows are solid (no see-through unfocused windows)" "grep -q 'inactive_opacity = 1.0' '$REPO/layer/default/hypr/looknfeel.conf'"
ck "games: tearing allowed and adaptive sync on"         "grep -q 'allow_tearing = true' '$REPO/layer/default/hypr/looknfeel.conf' && grep -q 'vrr = 2' '$REPO/layer/default/hypr/looknfeel.conf'"

# ── Appearance Studio: one saved update, recovery, and an original preset ───
theme_studio() { xdg_run "$REPO/layer/bin/prime-theme" "$@"; }
wall="$REPO/layer/wallpapers"
ck "invalid Studio values leave the theme alone" \
   'before="$(theme_studio --studio-state)"; ! theme_studio --studio-apply "$wall/prime-ember.jpg" invalid large && [ "$(theme_studio --studio-state)" = "$before" ]'
ck "Studio applies wallpaper, accent and size together" \
   'theme_studio --studio-apply "$wall/prime-ember.jpg" fb923c large &&
    theme_studio --studio-state | jq -e ".accent == \"fb923c\" and .text == \"large\" and (.wallpaper | endswith(\"prime-ember.jpg\")) and .previous" &&
    grep -q "#fb923c" "$H/.config/prime/theme/adw.css"'
ck "a second Apply preserves the original preset and updates the previous look" \
   'theme_studio --studio-apply "$wall/prime-aurora.jpg" 34d399 small &&
    theme_studio --studio-state | jq -e ".original[1] == \"60a5fa\" and .original[2] == \"default\"" &&
    jq -e ".previous[1] == \"fb923c\" and .previous[2] == \"large\"" "$H/.config/prime/theme.previous.json"'
ck "Restore previous puts the complete last look back" \
   'theme_studio --studio-restore &&
    theme_studio --studio-state | jq -e ".accent == \"fb923c\" and .text == \"large\" and (.wallpaper | endswith(\"prime-ember.jpg\"))"'

# ── a settings file that can't be read is never written over ───────────────
D="$T/dmg"; P="$D/.config/prime"; KEPT="$D/.config-backups/damaged"
fresh_home() { chmod -R u+rwX "$D" 2>/dev/null; rm -rf "$D"; mkdir -p "$P" "$D/.config/hypr"; : > "$D/.config/hypr/hyprland.conf"; }
dmg() { env -u DBUS_SESSION_BUS_ADDRESS HOME="$D" XDG_CONFIG_HOME="$D/.config" XDG_STATE_HOME="$D/.local/state" XDG_CACHE_HOME="$D/.cache" \
        XDG_DATA_HOME="$D/.local/share" XDG_RUNTIME_DIR="$T/run" PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 \
        PRIME_BACKUP_MEDIA="$T/none" "$@"; }
PS="$REPO/layer/bin/prime-settings"
change() { dmg "$PS" run change_setting '{"setting":"dock_size","value":"large"}'; }
same() { cmp "$1" "$T/before"; }
fresh_home
ck "no settings file: the defaults, nothing reported, and a change saves" \
   '[ -z "$(dmg "$PS" damaged)" ] && change | jq -e .ok && jq -e ".settings.dock_size == \"large\"" "$P/settings.json"'
try_damaged() {   # try_damaged <what> <printf text>
    fresh_home; change >/dev/null; printf "$2" > "$P/settings.json"; cp "$P/settings.json" "$T/before"
    ck "$1: every kind of change is refused in plain words and the file stays byte for byte" \
       'change | jq -e ".ok == false and (.message | test(\"nothing was changed.*start fresh\"))" &&
        ! dmg "$PS" run reset_settings "{\"section\":\"all\"}" && ! dmg "$PS" undo &&
        ! dmg "$PS" run add_shortcut "{\"keys\":\"Super+F9\",\"action\":\"prime\",\"target\":\"menu\"}" &&
        ! dmg "$PS" run add_window_rule "{\"match_class\":\"x\",\"mode\":\"float\"}" &&
        dmg "$PS" --night-light-tick && ! dmg "$PS" status && same "$P/settings.json" && [ ! -e "$KEPT" ]'
}
try_damaged "cut-off JSON" '{"settings": {"dock_size": "la'
try_damaged "an empty file" ''
try_damaged "not text" '\377\376\001'
try_damaged "a list, not settings" '[1, 2]'
try_damaged "settings of the wrong kind" '{"settings": [], "shortcuts": {}}'
ck "the assistant can't choose to start fresh" '! dmg env PRIME_ACTOR=ai "$PS" start-fresh settings && same "$P/settings.json" && [ ! -e "$KEPT" ]'
ck "start fresh keeps the damaged file byte for byte, then changes save again" \
   'dmg "$PS" start-fresh settings | grep -q "kept as ~/.config-backups/damaged/settings.json.damaged-" &&
    same "$KEPT"/settings.json.damaged-* && jq -e ".settings == {}" "$P/settings.json" && change | jq -e .ok'
ck "a second damaged file is kept beside the first, never over it" \
   'printf second > "$P/settings.json"; dmg "$PS" start-fresh settings && [ $(ls "$KEPT" | wc -l) = 2 ] && grep -qx second "$KEPT"/*'
ck "start fresh leaves a good settings file alone" 'cp "$P/settings.json" "$T/before"; ! dmg "$PS" start-fresh settings && same "$P/settings.json"'
fresh_home; ln -s "$D/unplugged/settings.json" "$P/settings.json"
ck "a link to a file that isn't there now is not replaced" 'change | jq -e ".ok == false" && [ -L "$P/settings.json" ]'
if [ "$(id -u)" != 0 ]; then
    fresh_home; echo '{"settings":{"dock_size":"small"}}' > "$P/settings.json"; cp "$P/settings.json" "$T/before"; chmod 000 "$P/settings.json"
    ck "a file that can't be opened is refused, not replaced" \
       'change | jq -e ".ok == false and (.message | test(\"opened\"))"; r=$?; [ "$(stat -c %a "$P/settings.json")" = 0 ] && [ $r = 0 ]'
    ck "…and start fresh keeps it, contents and permissions" \
       'dmg "$PS" start-fresh settings && [ "$(stat -c %a "$KEPT"/settings.json.damaged-*)" = 0 ] && chmod 600 "$KEPT"/* && same "$KEPT"/settings.json.damaged-*'
    fresh_home; echo "kb_variant = nodeadkeys" > "$D/.config/hypr/keyboard.conf"; chmod 000 "$D/.config/hypr/keyboard.conf"
    ck "a keyboard file that can't be opened is not replaced either" \
       '! dmg "$PS" run change_setting "{\"setting\":\"keyboard_layout\",\"value\":\"de\"}" && [ ! -e "$P/settings.json" ] && chmod 600 "$D/.config/hypr/keyboard.conf" && grep -q nodeadkeys "$D/.config/hypr/keyboard.conf"'
else
    echo "  SKIP  files that can't be opened (root can open everything)"
fi
fresh_home; change >/dev/null; dmg "$REPO/layer/bin/prime-desktop-backup" save good >/dev/null
printf broken > "$P/settings.json"; cp "$P/settings.json" "$T/before"
ck "restoring a saved copy brings the settings back and keeps the damaged file" \
   'dmg "$PS" run restore_desktop "{\"backup\":\"latest\"}" | jq -e .ok && jq -e ".settings.dock_size == \"large\"" "$P/settings.json" && same "$KEPT"/settings.json.damaged-*'

fresh_home; PN="$REPO/layer/bin/prime-notifications"; TT="$REPO/layer/bin/prime-timetable"; PB="$REPO/layer/bin/prime-backup"
ck "notifications: with no file yet, an app is remembered" 'dmg "$PN" --seen Mail && jq -e ".apps.Mail" "$P/notifications.json"'
printf '{"apps": {"Mail"' > "$P/notifications.json"; cp "$P/notifications.json" "$T/before"
ck "notifications: a damaged file survives an arriving notification and a change" \
   'dmg "$PN" --seen Chat && ! dmg "$PN" --set Mail off && ! dmg "$PN" --forget Mail && same "$P/notifications.json"'
ck "timetable: with no file yet, a reminder saves" 'dmg "$TT" --remind essay "in 20 minutes" && jq -e ".reminders[0].text == \"essay\"" "$P/timetable.json"'
printf '{"classes": [' > "$P/timetable.json"; cp "$P/timetable.json" "$T/before"
ck "timetable: a damaged file survives a reminder and the every-minute check" \
   '! dmg "$TT" --remind tea "in 20 minutes" && dmg "$TT" --tick && same "$P/timetable.json"'
ck "backup: with no file yet, automatic backups can be set" 'dmg "$PB" set-auto off | jq -e .ok && jq -e ".auto == false" "$P/backup.json"'
printf '{"id": "abc' > "$P/backup.json"; cp "$P/backup.json" "$T/before"
ck "backup: a damaged file survives set-auto, choose and forget" \
   'dmg "$PB" set-auto on | jq -e ".ok == false" && ! dmg "$PB" choose /none && ! dmg "$PB" forget && same "$P/backup.json"'
ck "each one is reported by name and can start fresh on its own" \
   '[ "$(dmg "$PS" damaged | cut -d: -f1 | xargs)" = "notifications backup timetable" ] && dmg "$PS" start-fresh timetable &&
    [ -e "$KEPT"/timetable.json.damaged-* ] && [ ! -e "$P/timetable.json" ] && [ "$(dmg "$PS" damaged | cut -d: -f1 | xargs)" = "notifications backup" ]'

fresh_home; mkdir -p "$P/addons.d"; A="$P/addons.d/student.settings.json"; addon() { dmg "$REPO/layer/bin/prime-core" addon config student "$@"; }
printf '{"focus_minutes": 4' > "$A"; cp "$A" "$T/before"
ck "an add-on's damaged settings survive a change, and a full reset keeps them" \
   '! addon focus_minutes 45 && ! addon focus_minutes --reset && same "$A" && addon --reset && same "$A".damaged-* && addon focus_minutes 45 && jq -e ".focus_minutes == 45" "$A"'

# ── password change: never on a command line, plain answers ───────────────
cat > "$T/fakepasswd" <<'EOF'
#!/usr/bin/env bash
read -r old; read -r new; read -r again
printf '%s\n' "$*" > "$(dirname "$0")/argv"
[ "$old" = right ] || { echo "passwd: Authentication token manipulation error" >&2; exit 10; }
[ "$new" = "$again" ] && exit 0
EOF
chmod +x "$T/fakepasswd"
pw() { printf '%s\n%s\n%s\n' "$1" "$2" "$3" | PRIME_PASSWD_CMD="$T/fakepasswd" "$REPO/layer/bin/prime-passwd"; }
ck "the right current password changes it"   "pw right newpass1 newpass1 | grep -q 'Password changed'"
ck "no password reaches passwd's command line" "[ -z \"\$(tr -d '\n' < '$T/argv')\" ]"
ck "a wrong current password says so"        "pw wrong newpass1 newpass1 | grep -q \"wasn't right\""
ck "two different new ones are caught first" "pw right newpass1 newpass2 | grep -q \"aren't the same\""
ck "a too-short new one is caught first"     "pw right abc abc | grep -q 'at least 6'"
ck "the app hands passwords over stdin only" "grep -q 'input=text' '$APP' && ! grep -q 'prime-passwd\", *row' '$APP'"

# ── the way in ─────────────────────────────────────────────────────────────
ck "Super+I opens Settings"                  "grep -q 'SUPER, I, Settings.*prime-system-settings' '$REPO/layer/default/hypr/bindings.conf'"
ck "Prime menu → Settings starts with All settings" \
   "jq -e '.sections[] | select(.id==\"settings\") | .items[0].cmd | test(\"prime-system-settings\")' '$REPO/layer/default/menu.json'"
ck "Start menu's Settings button opens it"   "grep -q '\"Settings\", \[os.path.join(BIN, \"prime-system-settings\")\]' '$REPO/layer/bin/prime-start'"
ck "it's in the app list as Settings"        "grep -q '^Name=Settings$' '$REPO/layer/applications/prime-settings.desktop' && grep -q 'prime-system-settings' '$REPO/layer/applications/prime-settings.desktop'"

# ── every page builds (needs GTK 4 + libadwaita and a display) ─────────────
PY="${PRIME_TEST_PY:-python3}"
if "$PY" -c "import gi; gi.require_version('Gtk','4.0'); gi.require_version('Adw','1')" 2>/dev/null && command -v xvfb-run >/dev/null; then
    env -u XDG_BACKEND -u XDG_SESSION_TYPE -u XAUTHORITY -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u DISPLAY \
        HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$H/.local/state" \
        XDG_CACHE_HOME="$H/.cache" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$T/run" \
        GDK_BACKEND=x11 GSK_RENDERER=cairo PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 PRIME_SETTINGS_DRY=1 \
        timeout 120 xvfb-run -a "$PY" "$APP" --selftest > "$T/st" 2>&1
    ck "all pages build, Home navigation and search work" "grep -q '^0 failure' '$T/st' && [ \$(grep -c '  PASS  ' '$T/st') -ge 23 ]"
    grep -q '^0 failure' "$T/st" || grep -E 'FAIL|Error|Traceback' "$T/st" | head -20
    # the question a person sees when the settings file is damaged, answered both ways
    fresh_home; printf '{"settings": {"dock_size"' > "$P/settings.json"; cp "$P/settings.json" "$T/before"
    env -u XDG_BACKEND -u XDG_SESSION_TYPE -u XAUTHORITY -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u DISPLAY \
        HOME="$D" XDG_CONFIG_HOME="$D/.config" XDG_STATE_HOME="$D/.local/state" XDG_CACHE_HOME="$D/.cache" \
        XDG_DATA_HOME="$D/.local/share" XDG_RUNTIME_DIR="$T/run" GDK_BACKEND=x11 GSK_RENDERER=cairo GTK_A11Y=none \
        GSETTINGS_BACKEND=memory PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 PRIME_SHOT="${PRIME_SHOT:-}" \
        timeout 120 dbus-run-session -- xvfb-run -a "$PY" -B - "$APP" > "$T/ask" 2>&1 <<'PYEOF'
import os, runpy, sys, time, traceback
from pathlib import Path
import gi
gi.require_version("Gtk", "4.0"); gi.require_version("Adw", "1")
from gi.repository import Adw, GLib, Gtk
prime = Path.home() / ".config/prime"
kept = Path.home() / ".config-backups/damaged"
settings = runpy.run_path(sys.argv[1], run_name="PrimeDamagedUI")
damaged = (prime / "settings.json").read_bytes()

def wait(until, seconds=20):
    end = time.monotonic() + seconds
    while not until():
        assert time.monotonic() < end, "no answer from the window"
        GLib.MainContext.default().iteration(False)
        time.sleep(.005)

def settle(s):
    end = time.monotonic() + s
    wait(lambda: time.monotonic() > end)

def check(win):
    said = []
    toast = win.toast
    win.toast = lambda t: (said.append(t), toast(t))
    wait(lambda: getattr(win, "damaged_dialog", None))
    d = win.damaged_dialog
    assert d.get_heading() == "Your settings file is damaged", d.get_heading()
    assert d.get_response_label("keep") == "Keep it and fix later" and d.get_response_label("fresh") == "Start fresh"
    assert d.get_close_response() == "keep" and "~/.config-backups/damaged" in d.get_body()
    settle(1)
    if os.environ.get("PRIME_SHOT"):
        snap = Gtk.Snapshot()
        Gtk.WidgetPaintable.new(win).snapshot(snap, win.get_width(), win.get_height())
        win.get_renderer().render_texture(snap.to_node(), None).save_to_png(os.environ["PRIME_SHOT"])
    print("ASKED", flush=True)
    d.close()                                          # Escape: keep it
    settle(.5)
    win.show("dock")
    row = next(w for w in walk(win.content_view.get_content()) if isinstance(w, Adw.SwitchRow))
    row.set_active(not row.get_active())               # a change on a page is refused
    settle(.5)
    assert any("nothing was changed" in t for t in said), said
    assert (prime / "settings.json").read_bytes() == damaged and not kept.exists()
    assert win.damaged_bar.get_revealed()
    print("KEPT", flush=True)
    win.damaged_bar.emit("button-clicked")
    asking = win.damaged_dialog
    win.ask_damaged()                                  # Settings opened again meanwhile: still one question
    assert asking is not None and win.damaged_dialog is asking
    win.damaged_dialog.emit("response", "fresh")
    wait(lambda: any(t.startswith("Started fresh") for t in said))
    settle(.5)
    assert [p.read_bytes() for p in kept.iterdir()] == [damaged] and not win.damaged_bar.get_revealed()
    print("FRESH", flush=True)

def walk(w):
    yield w
    c = w.get_first_child()
    while c:
        yield from walk(c)
        c = c.get_next_sibling()

def go(app):
    try:
        check(app.get_active_window())
    except Exception:
        traceback.print_exc()
    app.quit()
    return False

run = Adw.Application.run
Adw.Application.run = lambda app, args: (GLib.timeout_add(500, go, app), run(app, args))[1]
settings["gui"]()
PYEOF
    ck "a damaged settings file: Settings asks 'Keep it and fix later' or 'Start fresh'" "grep -qx ASKED '$T/ask'"
    ck "closing the question, then trying a change, leaves the file byte for byte" "grep -qx KEPT '$T/ask'"
    ck "Start fresh keeps the damaged file and clears the notice" "grep -qx FRESH '$T/ask'"
    grep -qx FRESH "$T/ask" || tail -20 "$T/ask"
else
    echo "  SKIP  page build (no GTK 4 / libadwaita / Xvfb here)"
fi
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail

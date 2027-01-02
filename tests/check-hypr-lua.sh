#!/usr/bin/env bash
# tests/check-hypr-lua.sh — Hyprland 0.57+ (Lua config) gets the same desktop as
# older Hyprland. layer/default/hypr/prime.lua reads Prime's .conf files under plain
# `lua` with a stand-in `hl` that records every call; prime-hypr is run against a
# stand-in hyprctl that claims 0.56 and then 0.57. Nothing touches the session.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }

# Hyprland 0.57 embeds Lua 5.5; prime.lua also runs on 5.4 (CI's Ubuntu)
LUA="$(command -v lua || command -v lua5.5 || command -v lua5.4)" ||
  { echo "  SKIP  lua is not installed (Hyprland 0.57 pulls it in)"; exit 0; }

# ── a home like an installed one: Prime's seed hyprland.conf, its layer, a theme ──
H="$T/home"; mkdir -p "$H/.local/share" "$H/.config/hypr" "$H/.config/prime/theme" "$T/run"
ln -s "$REPO" "$H/.local/share/prime-linux"
cp "$REPO/layer/seed/hypr/hyprland.conf" "$REPO/layer/seed/hypr/hyprland.lua" "$H/.config/hypr/"
printf 'monitor = HDMI-A-1, 1920x1080@144, 0x0, 1\n' > "$H/.config/hypr/monitors.conf"
printf 'env = LIBVA_DRIVER_NAME,radeonsi\n' > "$H/.config/hypr/hardware.conf"
printf 'source = %s/layer/addons/gaming/hypr.conf\n' "$REPO" > "$H/.config/hypr/addons.conf"
printf 'input {\n    kb_layout = us,de\n}\n' > "$H/.config/hypr/keyboard.conf"
printf '$accent = rgb(d4d4d8)\n$accent_border = rgba(d4d4d866)\n$prime_titlebar_text = 11\n' > "$H/.config/prime/theme/hyprland.conf"

# stand-in hl: every call is printed as one line; dispatchers are tables naming themselves
cat > "$T/mock.lua" <<'EOF'
local function show(v)
  if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. show(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end
local function rec(name)
  return function(...)
    local s, n = {}, select("#", ...)
    for i = 1, n do s[i] = show((select(i, ...))) end
    print(name .. "(" .. table.concat(s, ",") .. ")")
    return { modmask = 64, key = "x" }
  end
end
local function ns(prefix)
  return setmetatable({}, { __index = function(_, k)
    return function(...) return { dsp = prefix .. k, args = { ... } } end end })
end
local dsp = ns("")
for _, sub in ipairs({ "window", "workspace", "group", "cursor" }) do rawset(dsp, sub, ns(sub .. ".")) end
hl = setmetatable({
  dsp = dsp,
  plugin = { load = rec("plugin.load") },
  notification = { create = rec("notification.create") },
  get_loaded_plugins = function() return {} end,
  timer = function() return {set_enabled=rec("timer.set_enabled")} end,
  define_submap = function(name, fn) print("define_submap(" .. name .. ")"); fn(); print("end_submap") end,
  on = function(ev, fn) print("on(" .. ev .. ")"); fn(); print("end_on") end,
}, { __index = function(_, k) return rec(k) end })
dofile(os.getenv("HOME") .. "/.config/hypr/hyprland.lua")
print("errors=" .. #prime.errors)
for _, e in ipairs(prime.errors) do print("error: " .. e) end
EOF
HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock.lua" > "$T/out" 2>&1
O="$T/out"

echo "== Prime's .conf files read through prime.lua"
ck "new windows keep focus by default" "grep -qF 'config({input.follow_mouse=0})' $O"
ck "dock edges, grace period and window drops" '"$LUA" "$REPO/tests/desktop-interactions.lua" "$REPO/layer/default/hypr"'
ck "workspace drops use the button and window at release" 'python3 -B "$REPO/tests/check-workspace-drop.py"'
ck "every line is understood (no errors)"           "grep -qx 'errors=0' $O"
ck "sections become dotted options"                 "grep -qF 'config({general.gaps_in=4})' $O"
ck "nested sections close properly"                 "grep -qF 'config({decoration.blur.size=8})' $O && grep -qF 'config({dwindle.preserve_split=true})' $O"
ck "\$variables are filled in (theme accent)"       "grep -qF 'general.col.active_border=\"rgba(d4d4d866)\"' $O"
ck "group outlines use the theme"       "grep -qF 'group.col.border_active=\"rgba(d4d4d866)\"' $O"
ck "selected tabs use the theme"       "grep -qF 'group.groupbar.col.active=\"rgba(d4d4d866)\"' $O"
ck "hyphenated keys are renamed (tap-to-click)"     "grep -qF 'input.touchpad.tap_to_click=true' $O"
ck "bindd → bind with description"                  "grep -qF 'bind(\"SUPER + Q\",{args={},dsp=\"window.close\"},{description=\"Close window\"})' $O"
ck "Super+Space routes once to the deployed Spotlight" \
   "test \"\$(grep -Fc 'bind(\"SUPER + space\",' $O)\" = 1 && grep -F 'bind(\"SUPER + space\",' $O | grep -Fq '/layer/bin/prime-spotlight'"
ck "bind flags (e, l) → repeating, locked"          "grep -F 'XF86AudioRaiseVolume' $O | grep -q 'locked=true,repeating=true'"
ck "mouse binds drag and resize"                    "grep -F 'mouse:272' $O | grep -q 'window.drag' && grep -F 'mouse:273' $O | grep -q 'window.resize'"
ck "Super+F switches full screen"                   "grep -F '\"SUPER + F\"' $O | grep -q 'mode=\"fullscreen\"'"
ck "Super+Shift+F maximises with the bar"           "grep -F '\"SUPER + SHIFT + F\"' $O | grep -q 'mode=\"maximized\"'"
ck "Super+left snaps using the installed helper"    "grep -F '\"SUPER + left\"' $O | grep -q '/prime-snap l'"
ck "Super+Shift+left changes focus"                 "grep -F '\"SUPER + SHIFT + left\"' $O | grep -q 'dsp=\"focus\"'"
# Super+minus used to be a bare movetoworkspacesilent. It is prime-window now,
# because moving the window is only half of minimising — see tests/check-window.sh.
# The silent move itself still goes through prime-hypr, covered further down.
ck "minimising goes through prime-window"           "grep -F '\"SUPER + minus\"' $O | grep -q 'prime-window minimise'"
ck "Alt+Tab goes through prime-hypr"                "grep -F '\"ALT + Tab\"' $O | grep -q 'prime-hypr dispatch cyclenext'"
ck "the lock submap keeps its one shortcut"         "awk '/^define_submap\\(prime-locked\\)/{f=1;next} /^end_submap/{f=0} f' $O | grep -q 'prime-lock --now'"
ck "window rules: match + effects"                  "grep -F 'window_rule(' $O | grep -F 'prime-float' | grep -q 'float=true'"
ck "old-style layer rules (blur waybar)"            "grep -qF 'layer_rule({blur=true,match={namespace=\"waybar\"}})' $O"
ck "animations and curves"                          "grep -qF 'curve(\"spring\"' $O && grep -F 'animation(' $O | grep -q 'style=\"popin 85%\"'"
ck "the add-on's config is read too (gaming)"       "grep -qF 'config({render.direct_scanout=2})' $O && grep -qF 'prime-gaming' $O"
ck "monitors from monitors.conf"                    "grep -qF 'output=\"HDMI-A-1\"' $O"
ck "keyboard.conf wins over the default layout"     "[ \"\$(grep -F 'input.kb_layout' $O | tail -1)\" = 'config({input.kb_layout=\"us,de\"})' ]"
ck "exec-once runs at start, bar session included"  "awk '/^on\\(hyprland.start\\)/{f=1;next} /^end_on/{f=0} f' $O | grep -q 'prime-session.target'"
ck "title-bar options wait for the plugin"          "! grep -q 'plugin.hyprbars' $O"
ck "Welcome's no-title-bar rule waits for the plugin" "! grep -q 'hyprbars:no_bar' $O"

echo; echo "== explicit gradient override"
(
  printf '\ngeneral:col.active_border = rgba(ffffff44) $accent_border 45deg\n' >> "$H/.config/hypr/hyprland.conf"
  HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock.lua" > "$T/gradient" 2>&1
)
sed -i '$d' "$H/.config/hypr/hyprland.conf"
ck "a gradient becomes colours + angle" "grep -F 'colors={1=\"rgba(ffffff44)\",2=\"rgba(d4d4d866)\"}' $T/gradient | grep -qF 'angle=45'"

echo; echo "== a line it can't use is skipped, not fatal"
printf 'source = ~/.local/share/prime-linux/layer/default/hypr/prime.conf\nnonsense line\nbindd = SUPER, Z, x, nosuchdispatcher, 1\ngeneral {\n    gaps_out = 3\n}\n' > "$H/.config/hypr/hyprland.conf"
HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock.lua" > "$O" 2>&1
ck "both bad lines are reported, with file:line"    "grep -qx 'errors=2' $O && grep -q 'hyprland.conf:2' $O && grep -q 'hyprland.conf:3' $O"
ck "the lines after them still apply"               "grep -qF 'config({general.gaps_out=3})' $O"
ck "and they are listed for prime-doctor"           "[ \"\$(wc -l < $T/run/prime-hypr-errors)\" = 2 ]"
ck "you get told (a notification)"                  "grep -q 'notification.create' $O"

echo; echo "== the banner lines people rule their configs with are comments, not settings"
# "##" is a literal "#" in a value (a hex colour), but a line that *starts* with
# "#" is a comment however many hashes follow — otherwise every "### MONITORS ###"
# in a hand-written config gets reported as a setting nobody can read.
printf 'source = ~/.local/share/prime-linux/layer/default/hypr/prime.conf\n################\n### MONITORS ###\n#### four\n   # indented\ngeneral {\n    gaps_out = 3\n}\n' > "$H/.config/hypr/hyprland.conf"
HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock.lua" > "$O" 2>&1
ck "a wall of hashes is not a broken setting"       "grep -qx 'errors=0' $O"
ck "nothing is left for prime-doctor to report"     "[ ! -s $T/run/prime-hypr-errors ]"
ck "the settings around them still apply"           "grep -qF 'config({general.gaps_out=3})' $O"
printf 'source = ~/.local/share/prime-linux/layer/default/hypr/prime.conf\ngeneral {\n    col.active_border = ##ff0000\n    gaps_in = 4 # how far apart\n}\n' > "$H/.config/hypr/hyprland.conf"
HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock.lua" > "$O" 2>&1
ck "a hex colour still keeps its one hash"          "grep -qF 'general.col.active_border=\"#ff0000\"' $O"
ck "a comment after a setting is still trimmed"     "grep -qF 'general.gaps_in=4' $O"

echo; echo "== a title-bar button that doesn't name a text colour"
# hyprbars' hyprlang syntax lets the 5th field go; its Lua add_button doesn't —
# it fails the whole button. hyprbars picks white on a dark button and black on
# a light one when nobody said (barDeco.cpp, button.userfg), so Prime does too.
sed 's|plugin = { load = rec("plugin.load") },|plugin = { load = rec("plugin.load"), hyprbars = { add_button = rec("hyprbars.add_button") } },|' "$T/mock.lua" > "$T/mock-bars.lua"
printf 'plugin {\n    hyprbars {\n        hyprbars-button = rgb(ff5f57), 12, , hyprctl dispatch killactive\n        hyprbars-button = rgb(1a1a1a), 12, x, hyprctl dispatch fullscreen 1\n        hyprbars-button = rgb(28c840), 13, +, hyprctl dispatch fullscreen 1, rgba(0, 0, 0, 0.65)\n    }\n}\n' > "$H/.config/hypr/hyprland.conf"
HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock-bars.lua" > "$O" 2>&1
ck "the button is added, not dropped with an error" "grep -qx 'errors=0' $O && [ \"\$(grep -c 'hyprbars.add_button' $O)\" = 3 ]"
ck "with the plugin in, Welcome stays frameless"     "grep -F 'window_rule(' $O | grep -F 'org' | grep -F 'primelinux' | grep -F 'Welcome' | grep -q 'hyprbars:no_bar=true'"
ck "a light button gets dark text"                  "grep -F 'bg_color=\"rgb(ff5f57)\"' $O | grep -q 'fg_color=\"rgba(000000ff)\"'"
ck "a dark button gets light text"                  "grep -F 'bg_color=\"rgb(1a1a1a)\"' $O | grep -q 'fg_color=\"rgba(ffffffff)\"'"
ck "a colour that was named is left alone"          "grep -F 'bg_color=\"rgb(28c840)\"' $O | grep -qF 'fg_color=\"rgba(0, 0, 0, 0.65)\"'"

echo; echo "== an add-on's shortcut on a key Prime uses replaces Prime's"
# prime-addon --relink writes "unbind = MODS, KEY" into addons.conf before the
# add-on's own file. This stand-in keeps a real table of bindings (bind adds,
# unbind removes, and unbinding a key nobody bound does nothing, as hl.unbind is
# documented: fun(key): nil), so what is counted is what Hyprland would hold.
grep -v -e '^dofile(' -e '^print("errors=' -e '^for _, e in ipairs(prime.errors)' "$T/mock.lua" > "$T/mock-keys.lua"
cat >> "$T/mock-keys.lua" <<'EOF'
local held = {}
local function count(keys)
  local n, d = 0, nil
  for _, b in ipairs(held) do if b.keys == keys then n = n + 1; d = b.d end end
  return n, d
end
hl.bind = function(keys, d)
  held[#held + 1] = { keys = keys:lower(), d = d }
  return { modmask = keys:lower(), key = "" }
end
hl.unbind = function(keys)
  local kept = {}
  for _, b in ipairs(held) do if b.keys ~= keys:lower() then kept[#kept + 1] = b end end
  held = kept
end
EOF
cat >> "$T/mock-keys.lua" <<'EOF'
dofile(os.getenv("HOME") .. "/.config/hypr/hyprland.lua")
print("errors=" .. #prime.errors)
for _, e in ipairs(prime.errors) do print("error: " .. e) end
for _, k in ipairs({ "super + q", "super + shift + s", "super + ctrl + alt + f12" }) do
  local n, d = count(k)
  local reg = prime.bind_registry[k .. ":"]
  print(string.format("held[%s]=%d %s registry=%s", k, n, d and d.args and tostring(d.args[1]) or "-",
    reg and reg.args and tostring(reg.args[1]) or "-"))
end
EOF
cp "$REPO/layer/seed/hypr/hyprland.conf" "$H/.config/hypr/hyprland.conf"
mkdir -p "$T/addon"
printf 'bindd = SUPER, Q, Mine: close, exec, mine-q\nbindd = SUPER SHIFT, S, Mine: snip, exec, mine-snip\n' > "$T/addon/hypr.conf"
printf 'unbind = SUPER, Q\nunbind = SUPER SHIFT, S\nunbind = SUPER CTRL ALT, F12\nsource = %s/addon/hypr.conf\n' "$T" > "$H/.config/hypr/addons.conf"
HOME="$H" XDG_RUNTIME_DIR="$T/run" "$LUA" "$T/mock-keys.lua" > "$O" 2>&1
ck "Prime's Super+Q is really there to replace"      "grep -qF 'Close window' $REPO/layer/default/hypr/bindings.conf && grep -q '^bindd = SUPER, Q,' $REPO/layer/default/hypr/bindings.conf"
ck "a plain key: exactly one binding, the add-on's"  "grep -qx 'held\\[super + q\\]=1 mine-q registry=mine-q' $O"
ck "two modifiers: exactly one binding, the add-on's" "grep -qx 'held\\[super + shift + s\\]=1 mine-snip registry=mine-snip' $O"
ck "unbinding a key never bound is not an error"     "grep -qx 'errors=0' $O && grep -qx 'held\\[super + ctrl + alt + f12\\]=0 - registry=-' $O"
ck "…and nothing is left for prime-doctor to report" "[ ! -s $T/run/prime-hypr-errors ]"
cp "$REPO/layer/seed/hypr/hyprland.conf" "$H/.config/hypr/hyprland.conf"
printf 'source = %s/layer/addons/gaming/hypr.conf\n' "$REPO" > "$H/.config/hypr/addons.conf"

echo; echo "== prime-hypr: the old words on old Hyprland, Lua on 0.57"
F="$T/fake"; mkdir -p "$F"
cat > "$F/hyprctl" <<EOF
#!/bin/sh
echo "\$*" >> "$T/calls"
case "\$1" in version) cat "$T/version" ;; eval) echo ok ;; esac
EOF
chmod +x "$F/hyprctl"
ph() { rm -f "$T/calls"; HYPRLAND_INSTANCE_SIGNATURE="sig$RANDOM" XDG_RUNTIME_DIR="$T/run" PATH="$F:$PATH" bash "$REPO/layer/bin/prime-hypr" "$@"; }
echo '{"tag": "v0.56.2"}' > "$T/version"
ph dispatch workspace e+1
ck "0.56: dispatch passes straight through"         "grep -qx 'dispatch workspace e+1' $T/calls"
ph dispatch exit
ck "0.56: logout keeps the classic dispatcher"      "grep -qx 'dispatch exit' $T/calls"
ph keyword animations:enabled false
ck "0.56: keyword passes straight through"          "grep -qx 'keyword animations:enabled false' $T/calls"
echo '{"tag": "v0.57.0"}' > "$T/version"
ph dispatch movetoworkspacesilent special:minimized
ck "0.57: dispatch goes to prime.dispatch"          "grep -qF 'prime.dispatch([==[movetoworkspacesilent]==], [==[special:minimized]==])' $T/calls"
ph dispatch exec -- 'notify-send "a b"'
ck "0.57: exec keeps the whole command, quotes too" "grep -qF 'prime.dispatch([==[exec]==], [==[notify-send \"a b\"]==])' $T/calls"
ph keyword general:col.active_border "rgba(ffffff44) rgba(aabbcc66) 45deg"
ck "0.57: keyword goes to prime.set"                "grep -qF 'prime.set([==[general:col.active_border]==], [==[rgba(ffffff44) rgba(aabbcc66) 45deg]==])' $T/calls"
ck "the version is asked once per session"          "S=sigfixed; rm -f $T/calls; for i in 1 2; do HYPRLAND_INSTANCE_SIGNATURE=\$S XDG_RUNTIME_DIR=$T/run PATH=$F:\$PATH bash $REPO/layer/bin/prime-hypr dispatch workspace 1; done; [ \"\$(grep -c '^version' $T/calls)\" = 1 ]"

echo; echo "== power menu in Hyprland recovery (no Prime Lua loader)"
cp "$REPO/layer/bin/"{prime-hypr,prime-power-menu} "$F/"
cat > "$F/prime-panel" <<'EOF'
#!/bin/sh
case "$2" in
  Power) echo 4 ;;
  'Log out?') [ "$ANSWER" = confirm ] && echo 0 ;;
  *) exit 1 ;;
esac
EOF
cat > "$F/hyprctl" <<'EOF'
#!/bin/sh
case "$1" in
  version) echo '{"tag":"v0.57.2"}' ;;
  eval)
    if [ "$REJECT" = yes ]; then echo "dispatch unavailable"; exit 0; fi
    "$LUA" -e '
      hl = {
        dsp = {exit = function() return "logout" end},
        dispatch = function(d) assert(d == "logout"); print(d) end,
      }
    ' -e "$2" >> "$CALLS" || exit 1
    echo ok ;;
  *) exit 1 ;;
esac
EOF
printf '#!/bin/sh\necho warning >> "$CALLS"\n' > "$F/notify-send"
chmod +x "$F"/{prime-panel,hyprctl,notify-send}
power() {
    : > "$T/calls"
    HOME="$H" XDG_RUNTIME_DIR="$T/run" HYPRLAND_INSTANCE_SIGNATURE=recovery PATH="$F:$PATH" \
        LUA="$LUA" CALLS="$T/calls" ANSWER="$1" REJECT="${2:-no}" "$F/prime-power-menu"
}
ck "cancelled logout leaves the recovery session open" "power cancel && [ ! -s '$T/calls' ]"
ck "confirmed logout dispatches once without Prime loaded" "power confirm && [ \"\$(cat '$T/calls')\" = logout ]"
ck "a rejected logout is reported without forcing exit" "! power confirm yes && [ \"\$(cat '$T/calls')\" = warning ]"

echo; echo "== an existing install gets hyprland.lua (migration)"
mig() { HOME="$H" PRIME_LAYER="$REPO/layer" bash -eu "$REPO/layer/migrations/1793297266.sh" 2>/dev/null; }
rm -f "$H/.config/hypr/hyprland.lua"*; mig
ck "none → Prime's"                                 "grep -q prime-linux $H/.config/hypr/hyprland.lua"
printf 'hl.config({ autogenerated = true })\n' > "$H/.config/hypr/hyprland.lua"; mig
ck "Hyprland's autogenerated one → moved aside"     "grep -q prime-linux $H/.config/hypr/hyprland.lua && grep -q autogenerated $H/.config/hypr/hyprland.lua.autogenerated"
printf 'hl.config({ autogenerated = true })\n' > "$H/.config/hypr/hyprland.lua"
echo 'earlier settings' > "$H/.config/hypr/hyprland.lua.autogenerated"
ck "a second migration preserves an existing backup" "! mig && grep -qx 'earlier settings' '$H/.config/hypr/hyprland.lua.autogenerated' && grep -q autogenerated '$H/.config/hypr/hyprland.lua'"
printf 'hl.bind(\"SUPER + T\", hl.dsp.exec_cmd(\"x\"))\n' > "$H/.config/hypr/hyprland.lua"; mig
ck "one you wrote → left alone"                     "grep -q SUPER $H/.config/hypr/hyprland.lua && ! grep -q prime-linux $H/.config/hypr/hyprland.lua"

echo; [ $fail -eq 0 ] && echo "ALL PASSED" || { echo "$fail FAILED"; exit 1; }

#!/usr/bin/env bash
# Exercise Settings → managed .conf → Prime's Lua reader without a compositor.
# This verifies configuration precedence, not physical taps or libinput.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
lua="$(command -v lua || command -v lua5.5 || command -v lua5.4)" ||
    { echo "SKIP  Lua is unavailable"; exit 0; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
home="$tmp/home"
config="$home/.config/hypr"
defaults="$home/.local/share/prime-linux/layer/default/hypr"
mkdir -p "$config" "$defaults" "$tmp/run"
chmod 700 "$tmp/run"
cp "$repo/layer/seed/hypr/hyprland.lua" "$config/"
cp "$repo/layer/default/hypr/"{prime.lua,input.conf} "$defaults/"
# Load the real default input block, leaving out startup commands and plugins.
grep '^source = .*/input\.conf$' "$repo/layer/default/hypr/prime.conf" > "$config/hyprland.conf"

isolated() {
    env -i PATH=/usr/bin:/bin HOME="$home" XDG_RUNTIME_DIR="$tmp/run" TMPDIR="$tmp" \
        PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 PYTHONDONTWRITEBYTECODE=1 "$@"
}
settings() {
    isolated "$repo/layer/bin/prime-settings" "$@"
}
change() {
    settings run change_setting "{\"setting\":\"$1\",\"value\":\"$2\"}" | jq -e '.ok == true' >/dev/null
}
cat > "$tmp/read.lua" <<'LUA'
local values = {}
local native_open = io.open
io.open = function(p, m) if p == "/sys/class/dmi/id/product_name" then return nil end return native_open(p,m) end
hl = {
  config = function(opts)
    for key, value in pairs(opts) do values[key] = value end
  end,
  gesture = function() end,
  dsp = {workspace = {toggle_special = function() end}},
}
dofile(os.getenv("HOME") .. "/.config/hypr/hyprland.lua")
assert(#prime.errors == 0, table.concat(prime.errors, "\n"))
for i, key in ipairs({"tap_to_click", "disable_while_typing", "natural_scroll", "clickfinger_behavior"}) do
  local actual = values["input.touchpad." .. key]
  assert(type(actual) == "boolean" and tostring(actual) == arg[i],
         key .. " expected " .. arg[i] .. ", got " .. tostring(actual))
end
LUA
check() {
    isolated "$lua" "$tmp/read.lua" "$2" "$3" "$4" true
    echo "  PASS  $1"
}
check "default touchpad configuration" true true true
change touchpad_while_typing on
change natural_scroll off
change tap_to_click off
check "tap off overrides defaults without changing other preferences" false false false
change tap_to_click on
check "tap on retains typing and scroll preferences" true false false
settings undo >/dev/null
check "undo restores tap off" false false false
settings run reset_settings '{"section":"mouse"}' | jq -e '.ok == true' >/dev/null
check "mouse reset restores all touchpad defaults" true true true
settings undo >/dev/null
check "undo reset restores all three preferences" false false false

# Use the actual reader with fake system files, keeping the test deterministic
# on the affected laptop as well as on machines with no touchpad.
cat > "$tmp/guard.lua" <<'LUA'
local files = {
  ["/sys/class/dmi/id/product_name"] = "HP ProBook 450 G3\n",
  ["/var/lib/pacman/local/libinput-1.33.1-1.1/desc"] = "libinput",
  ["/proc/bus/input/devices"] = 'N: Name="SynPS/2 Synaptics TouchPad"\n'
}
local real = io.open
io.open = function(path, mode)
  if files[path] then
    return { read = function() return files[path] end, close = function() end }
  end
  return real(path, mode)
end
local seen = {}
hl = { config = function(options)
  local v = options["input.touchpad.tap_to_click"]
  if v ~= nil then table.insert(seen, v) end
end, gesture = function() end, dsp = {workspace = {toggle_special = function() end}} }
dofile(os.getenv("HOME") .. "/.config/hypr/hyprland.lua")
assert(#seen > 0 and #prime.errors == 0)
for _, v in ipairs(seen) do assert(v == false) end
assert(not pcall(prime.set, "input:touchpad:tap-to-click", "true"))
assert(pcall(prime.set, "input:touchpad:tap-to-click", "false"))
print("  PASS  affected hardware rejects enabling tap at startup and live")
for path, value in pairs(files) do
  files[path] = ""
  prime.set("input:touchpad:tap-to-click", "true")
  assert(seen[#seen] == true)
  files[path] = value
end
print("  PASS  only the affected model, touchpad and package together trigger the guard")
LUA
isolated "$lua" "$tmp/guard.lua"
isolated python3 - "$repo/layer/bin/prime-settings" <<'PY'
from unittest.mock import patch
import io, runpy, sys
scope = runpy.run_path(sys.argv[1])
files = {"/sys/class/dmi/id/product_name":"HP ProBook 450 G3\n",
         "/var/lib/pacman/local/libinput-1.33.1-1.1/desc":"libinput",
         "/proc/bus/input/devices":'N: Name="SynPS/2 Synaptics TouchPad"\n'}
def fixture(path, *args, **kwargs):
    if path not in files: raise FileNotFoundError
    return io.StringIO(files[path])
with patch("builtins.open",fixture):
    assert scope["tap_guard"]()
    try: scope["t_change_setting"](dict(setting="tap_to_click",value="on"))
    except scope["Refuse"]: pass
    else: raise AssertionError("toolbox exposed unsafe tap setting")
    scope["t_change_setting"](dict(setting="tap_to_click",value="off"))
    for path in list(files):
        data=files.pop(path)
        assert not scope["tap_guard"]()
        files[path]=data
print("  PASS  Settings and toolbox refuse tap only on the affected combination")
PY

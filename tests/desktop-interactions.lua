-- Exercise the handlers without starting the compositor or touching a real dock.
local layer = arg[1]
local cursor = { x = 55, y = 24 }
local mon = { x = -1280, y = -50 }
local hotspot = {namespace="hotspot", mapped=true, monitor=mon, pid=88, x=-800, y=730, w=320, h=20}
local dock = {namespace="nwg-dock", mapped=true, monitor=mon, pid=88, x=-800, y=680, w=320, h=70}
local bar = {namespace="waybar", mapped=true, x=-1280, y=-50, w=1280, h=34}
local layers = {bar, hotspot}
local window = {address="0x1ab", stable_id="1ab", at={x=-980,y=50}, size={x=550,y=330}}
local commands, bindings, plugins = {}, {}, {}
prime = {bin="/test"}
hl = {
  timer = function(fn, opts) assert(opts.type=="repeat"); return fn end,
  get_layers = function() return layers end,
  get_cursor_pos = function() return cursor end,
  get_active_window = function() return window end,
  get_loaded_plugins = function() return plugins end,
  exec_cmd = function(cmd) commands[#commands+1] = cmd end,
  unbind = function() end,
  bind = function(key, cb, opts)
    assert(opts and type(opts.description) == "string" and opts.description:find("%S"),
      "Missing binding description for " .. key)
    if not opts.mouse then bindings[opts.release and "release" or key] = cb end
  end,
  dsp = {window={drag=function() return {} end}}
}
dofile(layer.."/dock.lua")
local function tick(n)
  for _=1,n do prime.dock_timer() end
end
local function expect(text)
  assert(#commands == 1 and commands[1]:find(text, 1, true), text)
  commands = {}
end
cursor = {x=-1200,y=749}
tick(2)
expect("--show 88")
layers = {bar,hotspot,dock}
tick(1)
layers = {bar,hotspot}
tick(8)
assert(#commands == 0, "an app click must not reopen a dismissed dock")
cursor.y = 500
tick(1)
cursor.y = 749
tick(1)
expect("--show 88")
layers = {bar,hotspot,dock}
cursor = {x=-600,y=694}
tick(10)
cursor.y=300
tick(2)
cursor.y=694
tick(5)
assert(#commands == 0, "returning to the dock cancels hiding")
cursor.y=300
tick(4)
expect("--hide 88")
layers = {bar,dock}
tick(9)
assert(#commands == 0, "always visible has no hotspot")
layers = {bar,hotspot}
hotspot.x,hotspot.w,hotspot.y,hotspot.h = -1280,21,0,500
cursor.x=-1279
tick(2)
expect("--show 88")
hotspot.x=-21
cursor.x=-1
tick(6)
expect("--show 88")

dofile(layer.."/window-dnd.lua")
local function gesture(super, start_y, end_y)
  cursor = {x=-760,y=start_y}
  bindings[super and "SUPER + mouse:272" or "mouse:272"]()
  cursor = {x=-1150,y=end_y}
  bindings.release()
end
gesture(false,100,-34)
assert(#commands==0, "ordinary text drags must not move windows")
gesture(true,100,-34)
expect("--drop -1150 -34 0x1ab 1ab")
gesture(true,100,350)
expect("prime-snap drop")
plugins={{name="prime-workspace-drop"}}
gesture(true,100,-34)
assert(#commands==0, "native move takes precedence over edge snap")

-- Decorations sit above the client origin, including on an offset output.
local pending, moved
hl.timer = function(fn, opts) assert(opts.type == "oneshot"); pending = fn end
hl.get_config = function(k)
  return ({["general.border_size"]=2, ["plugin.hyprbars.bar_height"]=26})[k]
end
hl.dsp.window.move = function(spec) return spec end
hl.dispatch = function(spec) moved = spec end
hl.get_windows = function() return {window} end
mon.scale, mon.transform, mon.width, mon.height = 1.5, 1, 1200, 1920
mon.reserved = {left=0, top=34, right=0, bottom=0}
window.monitor, window.mapped, window.visible, window.floating = mon, true, true, true
dofile(layer.."/workarea.lua")
bindings.release()
assert(not pending and not moved, "leave ordinary clicks alone")
window.at.y = -42
bindings.release()
window.address = "0x123"
pending()
assert(not moved, "focus change must never move another window")
bindings["SUPER + Home"]()
assert(moved and moved.x == -980 and moved.y == 12, "clear bar, title and border")
window.at = {x=-410,y=550}
bindings.release()
pending()
assert(moved.x == -552 and moved.y == 418, "respect rotation and fractional scale")
moved, window.fullscreen = nil, 2
bindings["SUPER + Home"]()
window.fullscreen, window.floating = 0, false
bindings["SUPER + Home"]()
window.floating, window.visible = true, false
bindings["SUPER + Home"]()
assert(not moved, "skip fullscreen, tiled and invisible windows")

-- Hyprland also fires config.reloaded in --verify-config, where get_layers
-- can crash the verifier. Arm the listener on real session events only.
local events = {}
hl.on = function(name, fn) events[name] = fn end
prime.dock_timer = nil
hl.timer = function() error("timer started before a session event") end
dofile(layer.."/dock.lua")
assert(events["window.active"] and events["layer.opened"])
assert(not events["config.reloaded"])

-- hyprbars handles button events itself. The optional compositor listener
-- handles actual moves onto Waybar, including moves from native title bars.
-- Keep Super+drag, application headers and edge snapping usable without it.
local press

local function over_bar(pos)
  for _, layer in ipairs(hl.get_layers()) do
    if layer.namespace == "waybar" and layer.mapped and layer.w > layer.h
       and pos.x >= layer.x and pos.x < layer.x + layer.w
       and pos.y >= layer.y and pos.y < layer.y + layer.h then return true end
  end
  return false
end

local function record(super)
  press = nil
  local p, w = hl.get_cursor_pos(), hl.get_active_window()
  if not p or not w or not w.at or not w.size then return end
  -- A click on the bar or a selection in another window isn't a move.
  if p.x < w.at.x or p.x >= w.at.x + w.size.x
     or p.y < w.at.y - 30 or p.y >= w.at.y + w.size.y then return end
  press = { super = super, x = p.x, y = p.y, id = w.stable_id, addr = w.address,
            wx = w.at.x, wy = w.at.y, title = p.y < w.at.y }
end

local function release()
  local start = press
  press = nil
  if not start then return end
  local p = hl.get_cursor_pos()
  if not p or math.abs(p.x - start.x) + math.abs(p.y - start.y) < 12 then return end
  if over_bar(p) then
    -- Never race the compositor's completed move or snap its new neighbour.
    for _, plugin in ipairs(hl.get_loaded_plugins()) do
      if plugin.name == "prime-workspace-drop" then return end
    end
    local w = hl.get_active_window()
    if not w or w.stable_id ~= start.id or w.address ~= start.addr then return end
    if start.super or start.title or math.abs(w.at.x-start.wx) + math.abs(w.at.y-start.wy) > 4 then
      if w.address:match("^0x%x+$") and w.stable_id:match("^%x+$") then
        hl.exec_cmd(string.format('"$HOME/.local/share/prime-linux/layer/bin/prime-bar" --drop %d %d %s %s',
          math.floor(p.x), math.floor(p.y), w.address, w.stable_id))
      end
    end
  elseif start.super then
    hl.exec_cmd(prime.bin .. "/prime-snap drop")
  end
end

if not prime.user_overrode_super_drag then
  hl.unbind("SUPER + mouse:272")
  hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), {
    mouse = true, description = "Drag to move window",
  })
  hl.bind("SUPER + mouse:272", function() record(true) end, {
    non_consuming = true, description = "Track window drag to workspace",
  })
end
hl.bind("mouse:272", function() record(false) end, {
  non_consuming = true, description = "Track titlebar drag to workspace",
})
hl.bind("mouse:272", release, {
  release = true, non_consuming = true, ignore_mods = true,
  description = "Drop dragged window on workspace",
})

-- The GTK hotspot can miss an enter or leave, especially when the surface
-- under the pointer changes. Reconcile the real surfaces, never toggle a
-- guessed state. No IPC polling or child process on ordinary mouse movement.
local outside, cooldown, last_edge = 0, 0, nil

local function inside(p, box, pad)
  return p.x >= box.x - pad and p.x < box.x + box.w + pad
     and p.y >= box.y - pad and p.y < box.y + box.h + pad
end

local function at_edge(p, spot)
  local m = spot.monitor
  if m.width and m.height then
    local width, height = m.width, m.height
    if m.transform % 2 == 1 then width, height = height, width end
    if p.x < m.x or p.x >= m.x + width/m.scale or p.y < m.y or p.y >= m.y + height/m.scale then
      return false
    end
  end
  if spot.w > spot.h then
    return p.y >= spot.y + spot.h - 4 and p.y <= spot.y + spot.h
  elseif spot.x <= spot.monitor.x + 1 then
    return p.x >= spot.x and p.x < spot.x + 4
  else
    return p.x >= spot.x + spot.w - 4 and p.x <= spot.x + spot.w
  end
end

local function signal_dock(pid, action)
  cooldown = 4
  hl.exec_cmd(string.format('"$HOME/.local/share/prime-linux/layer/bin/prime-dock" --%s %d', action, pid))
end

local function check()
  local spot, dock, count = nil, nil, 0
  for _, layer in ipairs(hl.get_layers()) do
    if layer.mapped and layer.namespace == "hotspot" then
      spot, count = layer, count + 1
    elseif layer.mapped and layer.namespace == "nwg-dock" then
      dock = layer
    end
  end
  -- Always-visible mode has no hotspot. Leave other docks alone.
  if not spot or not spot.monitor or (dock and dock.pid ~= spot.pid) then
    if not spot and hl.on then prime.dock_timer:set_enabled(false) end
    outside, cooldown, last_edge = 0, 0, nil
    return
  end
  local p = hl.get_cursor_pos()
  if not p then return end
  if cooldown > 0 then cooldown = cooldown - 1 end
  -- With multiple outputs the native hotspots select the correct monitor.
  -- A show signal alone cannot move the surface between monitors.
  local edge = count == 1 and at_edge(p, spot)
  local key = edge and (spot.pid .. "/" .. spot.x .. "/" .. spot.y) or nil
  if not dock then
    outside = 0
    -- A click may dismiss the dock while still at the edge. Wait for
    -- a fresh entry instead of immediately bringing it back over the app.
    if key and key ~= last_edge then signal_dock(spot.pid, "show") end
  elseif edge or inside(p, dock, 5) then
    outside, cooldown = 0, 0
  else
    outside = outside + 1
    if outside >= 4 and cooldown == 0 then signal_dock(dock.pid, "hide") end
  end
  last_edge = key
end

-- Start on the first layer, not at load: --verify-config loads this file with
-- no compositor running, and a timer firing there segfaults Hyprland (rc 139)
-- inside hl.get_layers(). Any layer opening in a real session starts it; a
-- focus change after a reload re-arms it for layers that are already mapped.
local function start()
  if prime.dock_timer then prime.dock_timer:set_enabled(true)
  else prime.dock_timer = hl.timer(check, { timeout = 45, type = "repeat" }) end
end
if hl.on then
  hl.on("layer.opened", start)
  hl.on("window.active", start)
else start() end

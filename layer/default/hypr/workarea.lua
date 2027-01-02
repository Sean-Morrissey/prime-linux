-- Keep the title strip reachable after native drags, Super-drags and resizes.
-- Window positions include the monitor origin. Reserved edges are logical pixels.
local function target(w)
  if not w or not w.floating or w.hidden or not w.mapped or not w.visible
      or (w.fullscreen or 0) ~= 0 or not w.monitor then return end
  local m, pos, size = w.monitor, w.at, w.size
  local r = m.reserved
  local width, height = m.width, m.height
  if m.transform % 2 == 1 then width, height = height, width end
  local border = hl.get_config("general.border_size") or 2
  local title = hl.get_config("plugin.hyprbars.bar_height") or 0
  if w.group then
    title = title + (hl.get_config("group.groupbar.height") or 14)
      + (hl.get_config("group.groupbar.indicator_height") or 6) + 8
  end
  local left, top = m.x + r.left + border, m.y + r.top + border + title
  local right = m.x + math.floor(width / m.scale) - r.right - border
  local bottom = m.y + math.floor(height / m.scale) - r.bottom - border
  if right <= left or bottom <= top then return end
  local x = math.max(left, math.min(pos.x, right - size.x))
  local y = math.max(top, math.min(pos.y, bottom - size.y))
  if x ~= pos.x or y ~= pos.y then return x, y end
end

function prime.keep_visible(w)
  local x, y = target(w)
  if x then
    hl.dispatch(hl.dsp.window.move({window = "address:" .. w.address, x = x, y = y, relative = false}))
  end
end

-- Wait for the compositor to finish the move and any workspace drop. Never
-- follow focus to a different window. Ordinary clicks don't start a timer.
local function after_release()
  local w = hl.get_active_window()
  if not target(w) then return end
  local id, address = w.stable_id, w.address
  prime.workarea_timer = hl.timer(function()
    local current = hl.get_active_window()
    if current and current.stable_id == id and current.address == address then
      prime.keep_visible(current)
    end
  end, {type = "oneshot", timeout = 90})
end

for _, key in ipairs({"mouse:272", "mouse:273"}) do
  hl.bind(key, after_release, {
    release = true, non_consuming = true, ignore_mods = true, transparent = true,
    description = key == "mouse:272" and "Keep window in view after moving it"
      or "Keep window in view after resizing it",
  })
end
hl.bind("SUPER + Home", function()
  for _, w in ipairs(hl.get_windows({floating = true})) do prime.keep_visible(w) end
end, {description = "Bring covered windows back into view"})

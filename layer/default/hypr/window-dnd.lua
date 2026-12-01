-- Drag a window (via Super+Left-drag, hyprbars titlebar, or CSD headerbar)
-- and drop it onto a workspace button in the top bar to move it there.
-- Dropping anywhere else with Super held still triggers Prime's edge-snap.

local HOME = os.getenv("HOME") or ""
local RUNTIME = os.getenv("XDG_RUNTIME_DIR") or ("/run/user/" .. tostring(os.getenv("UID") or "1000"))
local PRIME_SNAP = (prime and prime.bin or (HOME .. "/.local/share/prime-linux/layer/bin")) .. "/prime-snap"

local drag = nil

local function sanitize_output(name)
  return (tostring(name or ""):gsub("[^%w%-_]", "_"))
end

local function read_geom(mon_name)
  local path = RUNTIME .. "/prime-bar/workspaces-geom-" .. sanitize_output(mon_name) .. ".json"
  local fh = io.open(path, "r")
  if not fh then return nil end
  local raw = fh:read("*a")
  fh:close()
  if not raw or raw == "" then return nil end

  local bar_h = tonumber(raw:match('"bar_h"%s*:%s*(%d+)')) or 34
  local buttons_str = raw:match('"buttons"%s*:%s*%[(.-)%]')
  local buttons = {}
  if buttons_str then
    for obj in buttons_str:gmatch("{(.-)}") do
      local ws = obj:match('"ws"%s*:%s*"([^"]*)"')
      local addr = obj:match('"addr"%s*:%s*"([^"]*)"')
      local x = tonumber(obj:match('"x"%s*:%s*(%-?%d+)'))
      local y = tonumber(obj:match('"y"%s*:%s*(%-?%d+)'))
      local w = tonumber(obj:match('"w"%s*:%s*(%-?%d+)'))
      local h = tonumber(obj:match('"h"%s*:%s*(%-?%d+)'))
      if x and y and w and h then
        buttons[#buttons + 1] = { ws = ws, addr = addr, x = x, y = y, w = w, h = h }
      end
    end
  end
  return { bar_h = bar_h, buttons = buttons }
end

local function record_press(is_super)
  local pos = hl.get_cursor_pos()
  local mon = hl.get_monitor_at_cursor()
  local win = hl.get_active_window()
  if not pos or not mon then
    drag = { active = false }
    return
  end

  local ly = pos.y - mon.y
  local geom = read_geom(mon.name)
  local bar_h = (geom and geom.bar_h) or 34
  if ly < bar_h then
    drag = { active = false }
    return
  end

  local in_titlebar = win ~= nil and win.at ~= nil and win.size ~= nil
    and pos.x >= (win.at.x - 2) and pos.x <= (win.at.x + win.size.x + 2)
    and pos.y >= (win.at.y - 30) and pos.y <= (win.at.y + 2)

  drag = {
    active = true,
    super = is_super,
    in_titlebar = in_titlebar,
    x = pos.x,
    y = pos.y,
    win_addr = win and win.address or nil,
    win_x = win and win.at and win.at.x or nil,
    win_y = win and win.at and win.at.y or nil,
    win_ws = win and win.workspace and win.workspace.name or nil,
  }
end

local function on_release()
  local d = drag
  drag = nil
  if not d or not d.active then return end

  local pos = hl.get_cursor_pos()
  local mon = hl.get_monitor_at_cursor()
  if not pos or not mon then return end

  local lx = pos.x - mon.x
  local ly = pos.y - mon.y

  if ly > 44 then
    if d.super then
      hl.exec_cmd(PRIME_SNAP .. " drop")
    end
    return
  end

  local moved_px = math.abs(pos.x - d.x) + math.abs(pos.y - d.y)
  local win = hl.get_active_window()
  local win_moved = (win ~= nil and d.win_addr ~= nil and win.address == d.win_addr
    and win.at ~= nil and d.win_x ~= nil
    and (math.abs(win.at.x - d.win_x) > 4 or math.abs(win.at.y - d.win_y) > 4))

  local is_win_drag = moved_px >= 12 and (d.super or d.in_titlebar or win_moved)
  if is_win_drag then
    local geom = read_geom(mon.name)
    if geom and ly <= geom.bar_h + 4 then
      for _, b in ipairs(geom.buttons) do
        if lx >= (b.x - 2) and lx <= (b.x + b.w + 2) then
          local target_ws = (b.ws and b.ws ~= "") and b.ws or b.addr
          local addr = d.win_addr or (win and win.address)
          if addr and target_ws and target_ws ~= "" and target_ws ~= d.win_ws then
            pcall(hl.dispatch, hl.dsp.window.move({
              workspace = target_ws,
              window = "address:" .. addr,
              follow = true,
            }))
          end
          return
        end
      end
    end
  end

  if d.super then
    hl.exec_cmd(PRIME_SNAP .. " drop")
  end
end

-- Replace Prime's SUPER + mouse:272 binds so dropping on a workspace button
-- takes priority over edge-snapping at the top screen edge.
pcall(hl.unbind, "SUPER + mouse:272")
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), {
  mouse = true,
  description = "Drag to move window",
})
hl.bind("SUPER + mouse:272", function() record_press(true) end, { non_consuming = true })
hl.bind("mouse:272", function() record_press(false) end, { non_consuming = true })
hl.bind("mouse:272", on_release, { release = true, non_consuming = true, ignore_mods = true })

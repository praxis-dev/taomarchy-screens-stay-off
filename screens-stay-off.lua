-- Screens stay off: a screen that was turned off stays off when it reconnects.
--
-- Some monitors drop off the cable a few seconds after their signal is turned
-- off and connect again right away. Hyprland lights every screen that
-- connects, so the lock screen (which turns the screens off 5 seconds after
-- locking) turned it off again, the monitor reconnected again, and so on:
-- the screen went on and off for as long as the notebook stayed locked.
--
-- Here: a screen that disconnects while it is off, and connects again within
-- `M.window_ms` while no other screen is lit, is turned off at once. A key
-- press or a mouse move lights the screens as before.

local M = {
  -- How long after going dark a disconnected screen is still taken for the
  -- same reconnecting one.
  window_ms = 30000,
  -- A file to write what happens to, for testing; nil for none.
  log_path = nil,
}

local function log(text)
  if not M.log_path then
    return
  end
  local file = io.open(M.log_path, "a")
  if file then
    file:write(os.date("%H:%M:%S "), text, "\n")
    file:close()
  end
end

-- Screens that went away while off: name -> a number that changes with every
-- disconnect, so an old timer does not forget a newer disconnect.
local dark = {}
local generation = 0

local function another_screen_is_lit(name)
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.name ~= name and monitor.dpms_status then
      return true
    end
  end
  return false
end

hl.on("monitor.removed", function(monitor)
  if not monitor or not monitor.name then
    return
  end
  log("removed " .. monitor.name .. " lit=" .. tostring(monitor.dpms_status))
  if monitor.dpms_status then
    dark[monitor.name] = nil
    return
  end
  generation = generation + 1
  local this_generation = generation
  local name = monitor.name
  dark[name] = this_generation
  hl.timer(function()
    if dark[name] == this_generation then
      dark[name] = nil
    end
  end, { timeout = M.window_ms, type = "oneshot" })
end)

hl.on("monitor.added", function(monitor)
  if not monitor or not monitor.name then
    return
  end
  local name = monitor.name
  log("added " .. name .. " was_dark=" .. tostring(dark[name] ~= nil))
  if not dark[name] or another_screen_is_lit(name) then
    dark[name] = nil
    return
  end
  hl.dispatch(hl.dsp.dpms({ action = "disable", monitor = name }))
  log("turned off " .. name)
end)

return M

-- Screens stay off: a screen that was turned off stays off when it reconnects.
--
-- Some monitors drop off the cable a few seconds after their signal is turned
-- off and connect again right away. Hyprland lights every screen that
-- connects, so the lock screen (which turns the screens off 5 seconds after
-- locking) turned it off again, the monitor reconnected again, and so on:
-- the screen went on and off for as long as the notebook stayed locked.
--
-- Here: a screen that disconnects while every screen is off is set aside, by
-- a `disabled` monitor rule, so Hyprland does not take it back when it
-- reconnects. It returns as soon as a screen is lit again (a key press or a
-- mouse move). Nothing is added or removed in between, so the bar and the
-- other per-screen parts of the shell are not rebuilt every few seconds.
--
-- A laptop with its lid closed has no other screen at that moment: Omarchy
-- had turned the laptop screen off, and turns it on again once the external
-- one is gone. The external screen is set aside all the same, the laptop
-- screen that comes back is turned off, and it stands in, dark under the lid,
-- until a key press lights it. Then the external screen returns and Omarchy
-- turns the laptop screen off again.
--
-- A machine with one screen and no lid cannot set it aside, as nothing would
-- be left to light: there the screen is turned off again each time it
-- reconnects within `M.window_ms`.

local M = {
  -- How long after going dark a disconnected screen is still taken for the
  -- same reconnecting one (a machine with one screen and no lid).
  window_ms = 30000,
  -- How often to look for a lit screen while one is set aside.
  poll_ms = 500,
  -- Lid closed: how long to wait for the laptop screen to come back as the
  -- stand-in, and for how long after that a lit screen is turned off instead
  -- of being taken for a key press (Omarchy lights it as it turns it on).
  standin_wait_s = 15,
  settle_s = 4,
  -- A screen given back may not come: a monitor in deep sleep drops off the
  -- cable as it is woken, and Hyprland leaves it disabled. It is given back
  -- again every `retry_ms`, `retries` times, and after that, if its cable is
  -- still connected, by a reload of the configuration.
  retry_ms = 2000,
  retries = 10,
  -- Where the kernel says whether a connector has a monitor: %d is the card,
  -- %s the connector name.
  cable_path = "/sys/class/drm/card%d-%s/status",
  -- Where the lid says whether it is closed.
  lid_paths = { "/proc/acpi/button/lid/LID/state", "/proc/acpi/button/lid/LID0/state" },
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

-- Hyprland's own placeholder for "no screen at all" is not a screen.
local function real(monitor)
  return monitor.name ~= "FALLBACK"
end

local function another_screen_is_lit(name)
  for _, monitor in ipairs(hl.get_monitors()) do
    if real(monitor) and monitor.name ~= name and monitor.dpms_status then
      return true
    end
  end
  return false
end

-- Screens set aside: name -> true. With the two times below, also kept in a
-- file, because a reload of the configuration starts this script anew and may
-- keep the rule; Omarchy reloads it each time it turns the laptop screen on
-- or off.
local held = {}
-- Until when a stand-in screen is waited for; 0 when none is.
local standin_until = 0
-- Until when a lit screen is turned off again instead of ending the wait.
local settle_until = 0
local STATE = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/taomarchy-screens-stay-off"
local polling = false

local function save()
  if next(held) == nil then
    os.remove(STATE)
    return
  end
  local file = io.open(STATE, "w")
  if file then
    for name in pairs(held) do
      file:write(name, "\n")
    end
    file:write("standin=", standin_until, "\n", "settle=", settle_until, "\n")
    file:close()
  end
end

-- How many screens Hyprland has besides `name`, and whether one is lit.
local function others(name)
  local count, lit = 0, false
  for _, monitor in ipairs(hl.get_monitors()) do
    if real(monitor) and monitor.name ~= name then
      count = count + 1
      lit = lit or monitor.dpms_status == true
    end
  end
  return count, lit
end

local function lid_closed()
  for _, path in ipairs(M.lid_paths) do
    local file = io.open(path, "r")
    if file then
      local text = file:read("*a") or ""
      file:close()
      return text:find("closed", 1, true) ~= nil
    end
  end
  return false
end

-- Screens given back that Hyprland has not taken yet: name -> tries left.
local returning = {}
local retrying = false

local function present(name)
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.name == name then
      return true
    end
  end
  return false
end

local function cable_connected(name)
  for card = 0, 7 do
    local file = io.open(M.cable_path:format(card, name), "r")
    if file then
      local text = file:read("*l") or ""
      file:close()
      return text == "connected"
    end
  end
  return false
end

local retry

local function retry_again()
  if not retrying and next(returning) ~= nil then
    retrying = true
    hl.timer(retry, { timeout = M.retry_ms, type = "oneshot" })
  end
end

retry = function()
  retrying = false
  local reload = false
  for name, left in pairs(returning) do
    if held[name] or present(name) then
      returning[name] = nil
    elseif left > 0 then
      returning[name] = left - 1
      hl.monitor({ output = name, disabled = false })
      log("returned " .. name .. " again")
    else
      returning[name] = nil
      if cable_connected(name) then
        reload = true
        log(name .. " did not come back: reloading")
      else
        log(name .. " did not come back: not connected")
      end
    end
  end
  if reload then
    hl.exec_cmd("hyprctl reload")
  end
  retry_again()
end

local function release(why)
  for name in pairs(held) do
    hl.monitor({ output = name, disabled = false })
    log("returned " .. name .. " (" .. why .. ")")
    returning[name] = M.retries
  end
  retry_again()
  held = {}
  standin_until = 0
  settle_until = 0
  save()
end

local function turn_off_lit_screens()
  for _, monitor in ipairs(hl.get_monitors()) do
    if real(monitor) and monitor.dpms_status then
      hl.dispatch(hl.dsp.dpms({ action = "disable", monitor = monitor.name }))
      log("turned off " .. monitor.name .. " (stand-in)")
    end
  end
end

local poll

local function poll_again()
  polling = true
  hl.timer(poll, { timeout = M.poll_ms, type = "oneshot" })
end

poll = function()
  polling = false
  if next(held) == nil then
    return
  end
  local count, lit = others(nil)
  local now = os.time()
  if count == 0 then
    if now < standin_until then
      poll_again()
    else
      release("no screen left")
    end
    return
  end
  if standin_until > 0 then
    standin_until = 0
    settle_until = now + M.settle_s
    save()
    log("a stand-in screen is here")
  end
  if not lit then
    poll_again()
  elseif now < settle_until and lid_closed() then
    turn_off_lit_screens()
    poll_again()
  else
    release("a screen is lit")
  end
end

local function hold(name, wait_for_standin)
  held[name] = true
  if wait_for_standin then
    standin_until = os.time() + M.standin_wait_s
  end
  save()
  hl.monitor({ output = name, disabled = true })
  log("set aside " .. name .. (wait_for_standin and ", waiting for a stand-in" or ""))
  if not polling then
    poll_again()
  end
end

hl.on("monitor.removed", function(monitor)
  if not monitor or not monitor.name or not real(monitor) then
    return
  end
  local name = monitor.name
  log("removed " .. name .. " lit=" .. tostring(monitor.dpms_status))
  if held[name] then
    return
  end
  if monitor.dpms_status then
    dark[name] = nil
    return
  end
  local count, lit = others(name)
  -- The name goes into a monitor rule and a file: only a plain connector name.
  if not lit and name:match("^[%w._-]+$") then
    if count > 0 then
      hold(name, false)
      return
    elseif lid_closed() then
      hold(name, true)
      return
    end
  end
  generation = generation + 1
  local this_generation = generation
  dark[name] = this_generation
  hl.timer(function()
    if dark[name] == this_generation then
      dark[name] = nil
    end
  end, { timeout = M.window_ms, type = "oneshot" })
end)

hl.on("monitor.added", function(monitor)
  if not monitor or not monitor.name or not real(monitor) then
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

-- Screens set aside before a reload: carry on watching, or give them back.
do
  local file = io.open(STATE, "r")
  if file then
    for line in file:lines() do
      local key, value = line:match("^(%a+)=(%d+)$")
      if key == "standin" then
        standin_until = tonumber(value)
      elseif key == "settle" then
        settle_until = tonumber(value)
      elseif line:match("^[%w._-]+$") then
        held[line] = true
      end
    end
    file:close()
    if next(held) == nil then
      os.remove(STATE)
    else
      for name in pairs(held) do
        hl.monitor({ output = name, disabled = true })
      end
      poll()
    end
  end
end

return M

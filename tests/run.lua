-- Runs the script against a stand-in for Hyprland's `hl`. Usage: lua tests/run.lua
local dir = os.getenv("TEST_DIR")
local state = dir .. "/taomarchy-screens-stay-off"
local lid = dir .. "/lid"
local failed = 0
local function check(what, ok)
  print((ok and "ok   " or "FAIL ") .. what)
  if not ok then failed = failed + 1 end
end
local function write(path, text)
  local f = assert(io.open(path, "w")); f:write(text); f:close()
end
local function exists(path)
  local f = io.open(path, "r"); if f then f:close() end; return f ~= nil
end

-- The lid is read from a file of the test, also while the script loads.
local real_open = io.open
io.open = function(path, mode)
  if path:match("^/proc/acpi/button/lid/") then path = lid end
  if path:match("^/sys/class/drm/") then path = dir .. "/cable" end
  return real_open(path, mode)
end

local clock = 1000
os.time = function() return clock end


-- A fresh Hyprland: screens, the handlers the script registers, what it did.
local function start(monitors, after_reload)
  -- a note of screens being given back belongs to the run before, unless this start is its reload
  if not after_reload then os.remove(state .. ".returning") end
  local world = { monitors = monitors, handlers = {}, timers = {}, rules = {}, dispatched = {}, commands = {} }
  hl = {
    get_monitors = function() return world.monitors end,
    on = function(event, fn) world.handlers[event] = fn end,
    timer = function(fn, options) table.insert(world.timers, { fn = fn, timeout = options.timeout }) end,
    monitor = function(rule) table.insert(world.rules, rule) end,
    exec_cmd = function(command) table.insert(world.commands, command) end,
    dispatch = function(what) table.insert(world.dispatched, what) end,
    dsp = { dpms = function(args) return args end },
  }
  world.script = dofile("screens-stay-off.lua")
  -- Runs the timers of one length that are waiting now, not the ones they start.
  function world.tick(timeout)
    local waiting = world.timers
    world.timers = {}
    for _, timer in ipairs(waiting) do
      if timer.timeout == timeout then timer.fn() else table.insert(world.timers, timer) end
    end
  end
  function world.last_rule() return world.rules[#world.rules] or {} end
  return world
end

local function screen(name, lit) return { name = name, dpms_status = lit } end

write(lid, "state:      open\n")
os.remove(state)

-- Lid open, both screens off, the external one drops off.
local w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
check("a dark screen that drops off is set aside", w.last_rule().output == "HDMI-A-1" and w.last_rule().disabled == true)
check("and written down for a reload", exists(state))
w.tick(500)
check("it stays aside while every screen is off", #w.rules == 1 and #w.timers > 0)
w.monitors[1].dpms_status = true
w.tick(500)
check("it returns when a screen is lit", w.last_rule().output == "HDMI-A-1" and w.last_rule().disabled == false)
check("and the note is gone", not exists(state))
w.tick(500)
check("nothing more happens after that", #w.rules == 2)

-- The lid closes while a screen is set aside.
w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
write(lid, "state:      closed\n")
w.tick(500)
check("it stays aside when the lid closes", #w.rules == 1 and #w.timers > 0)
write(lid, "state:      open\n")
os.remove(state)

-- A reload in between: the script starts anew.
w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w = start({ screen("eDP-1", false) })
check("a reload with the screens still off keeps it aside", w.last_rule().disabled == true and exists(state))
w.monitors[1].dpms_status = true
w.tick(500)
check("and it still returns when a screen is lit", w.last_rule().disabled == false and not exists(state))
write(state, "HDMI-A-1\n")
w = start({ screen("eDP-1", true) })
check("a reload with a screen lit gives it back", w.last_rule().disabled == false and not exists(state))
write(state, "HDMI-A-1\nstandin=0\nsettle=0\n")
w = start({})
check("a start with no screens gives it back", w.last_rule().disabled == false and not exists(state))
write(state, 'x" }) os.exit() --\n')
w = start({ screen("eDP-1", false) })
check("a name that is not a connector name is not used", #w.rules == 0)
os.remove(state)

-- Another screen is lit: nothing to do.
w = start({ screen("eDP-1", true) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
check("not set aside while another screen is lit", #w.rules == 0)
w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", true))
check("not set aside when it was lit itself", #w.rules == 0)

-- No other screen (lid closed): turned off again when it reconnects.
w = start({})
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
check("the only screen is not set aside", #w.rules == 0)
w.monitors = { screen("HDMI-A-1", true) }
w.handlers["monitor.added"](screen("HDMI-A-1", true))
check("it is turned off when it reconnects", #w.dispatched == 1 and w.dispatched[1].action == "disable" and w.dispatched[1].monitor == "HDMI-A-1")
w.handlers["monitor.removed"](screen("HDMI-A-1", true))
w.handlers["monitor.added"](screen("HDMI-A-1", true))
check("a screen that was lit is left alone", #w.dispatched == 1)

w = start({ screen("FALLBACK", true) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
check("Hyprland's placeholder does not count as a lit screen", #w.rules == 0 and #w.dispatched == 0)

-- Lid closed, the external screen is the only one, dark, and drops off.
write(lid, "state:      closed\n")
w = start({})
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
check("lid closed: the only screen is set aside", w.last_rule().output == "HDMI-A-1" and w.last_rule().disabled == true)
w.monitors = { screen("FALLBACK", true) }
w.tick(500)
check("it stays aside while the stand-in is awaited", #w.rules == 1 and #w.timers > 0)
-- The laptop screen is turned on, with a reload, and lit.
w = start({ screen("eDP-1", true) })
check("after the reload it is still aside", w.last_rule().disabled == true and exists(state))
check("and the lit stand-in is turned off, not taken for a key press",
  #w.dispatched == 1 and w.dispatched[1].action == "disable" and w.dispatched[1].monitor == "eDP-1")
w.monitors[1].dpms_status = false
clock = clock + 2
w.monitors[1].dpms_status = true
w.tick(500)
check("lit again while settling: turned off again", #w.dispatched == 2 and w.last_rule().disabled == true)
w.monitors[1].dpms_status = false
clock = clock + 10
w.tick(500)
check("dark stand-in: nothing happens", #w.rules == 1 and #w.dispatched == 2 and #w.timers > 0)
w.monitors[1].dpms_status = true
w.tick(500)
check("a key press lights the stand-in: the screen returns", w.last_rule().output == "HDMI-A-1" and w.last_rule().disabled == false and not exists(state))

-- The stand-in never comes.
w = start({})
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
clock = clock + 5
w.tick(500)
check("no stand-in yet: still aside", w.last_rule().disabled == true)
clock = clock + 20
w.tick(500)
check("no stand-in at all: the screen is given back", w.last_rule().disabled == false and not exists(state))

-- The lid is opened while the stand-in settles.
w = start({})
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w.monitors = { screen("eDP-1", false) }
w.tick(500)
write(lid, "state:      open\n")
w.monitors[1].dpms_status = true
w.tick(500)
check("lid opened: the lit screen is kept and the other returns", #w.dispatched == 0 and w.last_rule().disabled == false)

-- A screen given back that Hyprland does not take (monitor in deep sleep).
write(dir .. "/cable", "connected\n")
w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w.monitors[1].dpms_status = true
w.tick(500)
check("given back once", #w.rules == 2)
w.tick(2000)
check("not there after a while: given back again", #w.rules == 3 and w.last_rule().disabled == false)
table.insert(w.monitors, screen("HDMI-A-1", true))
w.tick(2000)
w.tick(2000)
check("once it is there, nothing more", #w.rules == 3 and #w.timers == 0 and #w.commands == 0)

w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w.monitors[1].dpms_status = true
w.tick(500)
for _ = 1, 10 do w.tick(2000) end
check("ten more tries, no reload yet", #w.rules == 12 and #w.commands == 0)
w.tick(2000)
check("still connected and not back: the configuration is reloaded", #w.commands == 1 and w.commands[1] == "hyprctl reload" and #w.timers == 0)

write(dir .. "/cable", "disconnected\n")
w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w.monitors[1].dpms_status = true
w.tick(500)
for _ = 1, 11 do w.tick(2000) end
check("unplugged for real: no reload", #w.commands == 0 and #w.timers == 0)

-- A screen that Hyprland lists again, with no picture (a size of 0).
local function sized(name, lit, width, height)
  return { name = name, dpms_status = lit, width = width, height = height, refresh_rate = 60, x = 1280, y = 0, scale = 1 }
end
write(dir .. "/cable", "connected\n")
w = start({ sized("eDP-1", false, 1920, 1200) })
w.handlers["monitor.removed"](sized("HDMI-A-1", false, 1920, 1080))
w.monitors[1].dpms_status = true
w.tick(500)
check("given back as it was: mode, place and scale", w.last_rule().disabled == false and w.last_rule().mode == "1920x1080@60.00"
  and w.last_rule().position == "1280x0" and w.last_rule().scale == 1)
table.insert(w.monitors, sized("HDMI-A-1", true, 0, 0))
w.tick(2000)
check("listed with no picture: not taken for back, turned off first", #w.rules == 3 and w.last_rule().disabled == true)
w.tick(300)
check("and given back again with its mode", #w.rules == 4 and w.last_rule().disabled == false and w.last_rule().mode == "1920x1080@60.00")
w.monitors[2].width, w.monitors[2].height = 1920, 1080
w.tick(2000)
w.tick(2000)
check("with a picture: nothing more", #w.rules == 4 and #w.timers == 0 and #w.commands == 0 and not exists(state .. ".returning"))

-- Still no picture after every try: one reload, and the tries go on after it.
w = start({ sized("eDP-1", true, 1920, 1200), sized("HDMI-A-1", true, 0, 0) })
w.handlers["monitor.added"](w.monitors[2])
w.tick(3000)
check("added with no picture: it is given back", exists(state .. ".returning"))
for _ = 1, 10 do w.tick(2000); w.tick(300) end
check("ten tries, no reload yet", #w.commands == 0)
w.tick(2000)
check("then one reload", #w.commands == 1 and w.commands[1] == "hyprctl reload" and exists(state .. ".returning"))
w = start({ sized("eDP-1", true, 1920, 1200), sized("HDMI-A-1", true, 0, 0) }, true)
check("after the reload it is given back again", w.last_rule().output == "HDMI-A-1" and w.last_rule().disabled == false and #w.timers > 0)
for _ = 1, 61 do w.tick(2000); w.tick(300) end
check("and never a second reload", #w.commands == 0 and #w.timers == 0 and not exists(state .. ".returning"))

w = start({ screen("eDP-1", false) })
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w.monitors[1].dpms_status = true
w.tick(500)
w.monitors[1].dpms_status = false
w.handlers["monitor.removed"](screen("HDMI-A-1", false))
w.tick(2000)
check("set aside again meanwhile: not given back", w.last_rule().disabled == true)
os.remove(state)

os.exit(failed == 0 and 0 or 1)

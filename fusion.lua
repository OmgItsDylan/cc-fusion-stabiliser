-- BFR Fusion Stabiliser (CC: Tweaked)
-- For Better Fusion Reactor (Mekanism addon), 1.20.x / 1.21.x.
--
-- BFR exposes no reactivity getter, only adjustReactivity(delta). But efficiency is
-- a pure function of the distance between current and target reactivity:
--   eff = min(100, 22 / (d/100 + 0.2)) - 10      (max 90%, reached when d <= 2)
-- so we invert it to get the exact distance, then only need to find the direction.
--
-- Injection rate is only changed when you press the buttons (monitor or computer
-- screen) or the arrow keys; the controller itself never touches it.

-- ===== CONFIG =====
local SIDE        = nil   -- nil = auto-find; or e.g. "back" / "fusionReactorLogicAdapter_0"
local MONITOR     = nil   -- nil = auto-find (none is fine); or e.g. "top" / "monitor_0"
local EFF_OK      = 88    -- hold still above this (90 is the max possible)
local ADJUST_WAIT = 5.5   -- adjustReactivity is applied over 100 ticks (5s); wait it out
local INJ_MIN     = 2     -- injection buttons won't go below this (0 would put the reactor out)
local INJ_MAX     = 500   -- mod's hard cap
-- ==================

-- Append errors to fusion.log so they can be read in full (screen can't scroll)
local function log(msg)
  local f = fs.open("fusion.log", "a")
  if f then f.writeLine(("[day %d %s] %s"):format(os.day(), textutils.formatTime(os.time(), true), msg)); f.close() end
end

-- Mekanism hides multiblock methods while the reactor is unformed, so match by
-- type name too, and call methods by name each time instead of a wrapped table.
local function isReactor(name)
  if peripheral.getType(name):lower():find("fusionreactorlogicadapter") then return true end
  local p = peripheral.wrap(name)
  return p and p.getEfficiency ~= nil and p.adjustReactivity ~= nil
end
local function findReactor()
  if SIDE then return peripheral.isPresent(SIDE) and SIDE or nil end
  -- Check every attached peripheral (sides + wired modem network)
  for _, n in ipairs(peripheral.getNames()) do
    if isReactor(n) then return n end
  end
end

local function saveMethods()
  -- Save peripherals to a file instead of printing (screen can't scroll)
  local f = fs.open("methods.txt", "w")
  for _, n in ipairs(peripheral.getNames()) do
    f.writeLine(n .. " (" .. tostring(peripheral.getType(n)) .. ")")
    for _, m in ipairs(peripheral.getMethods(n) or {}) do f.writeLine("  " .. m) end
  end
  f.close()
end

-- After a server restart the modem network / reactor chunk can take a while to
-- come up, so wait for the reactor instead of exiting.
local name = findReactor()
if not name then
  local started, saved = os.clock(), false
  term.clear(); term.setCursorPos(1, 1)
  print("BFR Stabiliser")
  print("Waiting for reactor...")
  while not name do
    if not saved and os.clock() - started > 30 then
      saveMethods(); saved = true
      print("Still not found after 30s.")
      print("Peripheral list: 'edit methods.txt'")
      log("reactor not found after 30s, still waiting")
    end
    local timer = os.startTimer(2)
    repeat
      local ev, id = os.pullEvent()
    until ev == "peripheral" or (ev == "timer" and id == timer)
    name = findReactor()
  end
  log("reactor found: " .. name)
end

-- Cache the reactor's method list (it changes when the reactor forms/unforms).
-- Refreshed on peripheral events and whenever a call fails, not on every call.
local methods = {}
local function refreshMethods()
  methods = {}
  if peripheral.isPresent(name) then
    for _, m in ipairs(peripheral.getMethods(name) or {}) do methods[m] = true end
  end
end
refreshMethods()
local function has(method) return methods[method] == true end

-- r.someMethod(...) always calls the live peripheral by name
local r = setmetatable({}, { __index = function(_, k)
  return function(...) return peripheral.call(name, k, ...) end
end })


-- The monitor can also attach late after a restart; re-checked on peripheral events.
local mon, monName
local function findMonitor()
  local m = MONITOR and peripheral.wrap(MONITOR) or peripheral.find("monitor")
  local n = m and peripheral.getName(m)
  if n == monName then return false end
  mon, monName = m, n
  if mon then
    mon.setTextScale(1)
    local w = mon.getSize()
    if w < 29 then mon.setTextScale(0.5) end
  end
  return true
end
findMonitor()

local function distance(eff)
  -- invert eff = 22/(d/100+0.2) - 10
  return math.max(0, 100 * (22 / (eff + 10) - 0.2))
end

local function si(v, unit)
  local s = { "", "k", "M", "G", "T", "P" }
  local i = 1
  while math.abs(v) >= 1000 and i < #s do v = v / 1000; i = i + 1 end
  return ("%.2f %s%s"):format(v, s[i], unit)
end

-- ===== Shared state =====
-- One sampler reads the reactor; the controller and display both use the result.
-- Each Mekanism call costs a server tick, so this keeps it to ~6 calls/s.
local state = { present = false, formed = false, ignited = false,
                eff = 0, err = 0, inj = 0, plasma = 0, case = 0, prod = 0 }
local dir, status, statusColor = 1, "starting", colors.yellow

local function sample()
  state.present = peripheral.isPresent(name)
  if not state.present then state.formed, state.ignited = false, false; return end
  if not has("getEfficiency") then refreshMethods() end
  state.formed = has("getEfficiency")
  if not state.formed then state.ignited = false; return end

  local ok, e = pcall(function()
    state.eff    = r.getEfficiency()
    state.err    = r.getErrorLevel()
    state.inj    = r.getInjectionRate()
    state.plasma = r.getPlasmaTemperature()
    state.case   = r.getCaseTemperature()
    state.prod   = r.getProductionRate()
    -- 1.21 has isIgnited; 1.20 doesn't, but efficiency is exactly 0 when not
    -- burning (and >= 8.3 when burning), so use that as a fallback.
    if has("isIgnited") then state.ignited = r.isIgnited() else state.ignited = state.eff > 0 end
  end)
  if not ok then
    refreshMethods()        -- most likely the reactor just unformed
    state.formed = has("getEfficiency")
    if state.formed then log("sample: " .. tostring(e)) end
  end
end

local function redraw() os.queueEvent("fusion_redraw") end

-- ===== Display =====
local function bar(t, y, label, value, max, color)
  local w = t.getSize()
  t.setCursorPos(1, y); t.setBackgroundColor(colors.black); t.setTextColor(colors.white)
  t.write(("%-6s %5.1f%%"):format(label, value))
  local bx = 14
  local bw = w - bx
  if bw < 4 then return end
  local fill = math.floor(bw * math.max(0, math.min(1, value / max)) + 0.5)
  t.setCursorPos(bx + 1, y)
  t.setBackgroundColor(color); t.write((" "):rep(fill))
  t.setBackgroundColor(colors.gray); t.write((" "):rep(bw - fill))
  t.setBackgroundColor(colors.black)
end

local function line(t, y, label, value, color)
  t.setCursorPos(1, y); t.setTextColor(colors.lightGray); t.write(label)
  t.setTextColor(color or colors.white); t.write(value)
end

-- Injection buttons: { label, delta }
local BUTTONS = { { "-10", -10 }, { "-2", -2 }, { "+2", 2 }, { "+10", 10 } }
local hitboxes = {}  -- [target] = { {x1, x2, y, delta}, ... }

local function drawButtons(t, y, color)
  local boxes, x = {}, 1
  for _, b in ipairs(BUTTONS) do
    local text = " " .. b[1] .. " "
    t.setCursorPos(x, y)
    t.setBackgroundColor(color and (b[2] < 0 and colors.red or colors.green) or colors.gray)
    t.setTextColor(colors.white)
    t.write(text)
    boxes[#boxes + 1] = { x, x + #text - 1, y, b[2] }
    x = x + #text + 1
  end
  t.setBackgroundColor(colors.black)
  hitboxes[t] = boxes
end

local function drawTo(t, s)
  t.setBackgroundColor(colors.black); t.clear()
  local w, h = t.getSize()
  local color = t.isColor()

  t.setCursorPos(1, 1); t.setTextColor(color and colors.cyan or colors.white)
  t.write("BFR Fusion Stabiliser")

  local effCol = s.eff >= EFF_OK and colors.lime or s.eff >= 50 and colors.yellow or colors.red
  local errCol = s.err < 25 and colors.lime or s.err < 60 and colors.orange or colors.red
  bar(t, 3, "Eff", s.eff, 90, color and effCol or colors.white)
  bar(t, 4, "Error", s.err, 100, color and errCol or colors.white)

  if h >= 9 then
    line(t, 6, "Output  ", si(s.prod, "J/t"), colors.lime)
    line(t, 7, "Fuel    ", ("%d mB/t"):format(s.inj))
    line(t, 8, "Plasma  ", si(s.plasma, "K"))
    line(t, 9, "Case    ", si(s.case, "K"))
  end
  if h >= 11 then
    drawButtons(t, h - 1, color)
  else
    hitboxes[t] = nil
  end
  line(t, h, "", status:sub(1, w), color and statusColor or colors.white)
end

-- Only redraw when something visible changed (saves monitor network traffic)
local lastShown
local function draw()
  local shown = ("%.1f|%.1f|%d|%s|%s|%s|%s"):format(state.eff, state.err, state.inj,
    si(state.prod, ""), si(state.plasma, ""), si(state.case, ""), status)
  if shown == lastShown then return end
  lastShown = shown
  drawTo(term, state)
  if mon then pcall(drawTo, mon, state) end
end

local function display()
  while true do
    draw()
    local ev = os.pullEvent()
    if ev == "monitor_resize" or ev == "term_resize" then lastShown = nil end
  end
end

-- ===== Control loop =====
local function setStatus(text, col)
  status, statusColor = text, col
  redraw()
end

local function control()
  while true do
    local ok, e = pcall(function()
      sample()
      redraw()
      if not state.present then setStatus("Reactor disconnected", colors.red); sleep(2); return end
      if not state.formed then setStatus("Reactor not formed", colors.red); sleep(2); return end
      if not state.ignited then setStatus("Not ignited", colors.red); sleep(2); return end

      if state.eff >= EFF_OK then
        setStatus("Locked on", colors.lime)
        sleep(1); return
      end

      local d = math.min(100, distance(state.eff))
      setStatus(("Correcting %s%.1f"):format(dir > 0 and "+" or "-", d), colors.yellow)
      r.adjustReactivity(dir * d)
      sleep(ADJUST_WAIT)

      -- If we didn't get closer, target is the other way (or we hit 0/100)
      sample()
      if distance(state.eff) >= d - 0.5 then dir = -dir end
    end)
    if not ok then
      setStatus("Err: " .. tostring(e), colors.red)
      log(tostring(e))
      sleep(2)
    end
  end
end

-- ===== Injection rate input =====
local function changeInjection(delta)
  local cur = state.inj
  local new = math.max(INJ_MIN, math.min(INJ_MAX, cur + delta))
  new = new - new % 2
  if new ~= cur then
    local ok, e = pcall(r.setInjectionRate, new)
    if ok then state.inj = new else log("setInjectionRate: " .. tostring(e)) end
  end
  redraw()
end

local function hit(t, x, y)
  for _, b in ipairs(hitboxes[t] or {}) do
    if y == b[3] and x >= b[1] and x <= b[2] then changeInjection(b[4]); return end
  end
end

local function input()
  while true do
    local ev, a, x, y = os.pullEvent()
    if ev == "monitor_touch" and mon and a == monName then
      hit(mon, x, y)
    elseif ev == "mouse_click" then
      hit(term, x, y)
    elseif ev == "key" then
      if a == keys.up then changeInjection(2)
      elseif a == keys.down then changeInjection(-2)
      elseif a == keys.pageUp then changeInjection(10)
      elseif a == keys.pageDown then changeInjection(-10)
      end
    elseif ev == "peripheral" or ev == "peripheral_detach" then
      refreshMethods()
      if findMonitor() then lastShown = nil; redraw() end
    end
  end
end

-- Never stay dead: if anything crashes, log it and restart after 5s.
-- Only Ctrl+T (Terminated) stops the program.
while true do
  local ok, e = pcall(parallel.waitForAny, control, display, input)
  if ok or e == "Terminated" then break end
  log("crash: " .. tostring(e) .. " (restarting in 5s)")
  printError(e)
  printError("Restarting in 5s. Details: 'edit fusion.log'")
  sleep(5)
  lastShown = nil
end

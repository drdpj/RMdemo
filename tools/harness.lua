-- RMdemo - a demo for the Research Machines LINK 480Z
-- Copyright (C) 2026 Daniel Jameson
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

-- MAME autoboot script for testing the demo on the rm480z driver.
-- Environment:
--   DEMO_KEYS   "time:key;time:key" (ioport field names; "Shift+name" for shifted keys)
--   DEMO_SNAP   comma-separated emulated times for screen snapshots
--   DEMO_IOTRACE=1  log CPU writes to CTC (20-23), SIO (24-27), control (18-1D) ports
--   DEMO_REGS   comma-separated times at which to print CPU registers
local machine = manager.machine
local cpu = machine.devices[":maincpu"]
local function now() return machine.time:as_double() end

if os.getenv("DEMO_IOTRACE") then
  local io = cpu.spaces["io"]
  demo_tap = io:install_write_tap(0x0000, 0xffff, "demo_w", function(off, data, mask)
    local p = off & 0xff
    if (p >= 0x20 and p <= 0x27) or (p >= 0x19 and p <= 0x1d) then
      print(string.format("%10.6f OUT %04X %02X pc=%04X", now(), off, data, cpu.state["PC"].value))
    end
  end)
end

-- DEMO_HRGCHECK=1: count writes to the HRG data port (3Bh) the real board would not take: memory
-- closed (mode bit 6 set) and not in a line blank. Also counts palette strobes outside frame blank.
hrg_bad, hrg_good, pal_out = 0, 0, 0
if os.getenv("DEMO_HRGCHECK") then
  local io = cpu.spaces["io"]
  local screen = machine.screens[":screen"]
  local open = false
  hrg_tap = io:install_write_tap(0x0000, 0xffff, "hrgcheck", function(off, data, mask)
    local p = off & 0xff
    if p == 0x3a then
      open = (data & 0x40) == 0
      if (data & 0x80) ~= 0 and not screen:vblank() then pal_out = pal_out + 1 end
    elseif p == 0x3b then
      if open or screen:hblank() then hrg_good = hrg_good + 1 else hrg_bad = hrg_bad + 1 end
    end
  end)
end

-- DEMO_PROFILE="t0,t1": count program reads by 16-byte block between emulated times t0 and t1, then
-- print them ("PROF addr count"), for a rough profile.
if os.getenv("DEMO_PROFILE") then
  local t0, t1 = string.match(os.getenv("DEMO_PROFILE"), "([%d%.]+),([%d%.]+)")
  t0, t1 = tonumber(t0), tonumber(t1)
  local counts, on, done = {}, false, false
  local prog = cpu.spaces["program"]
  prof_tap = prog:install_read_tap(0x0000, 0xffff, "prof", function(off, data, mask)
    if on then local k = off >> 4; counts[k] = (counts[k] or 0) + 1 end
  end)
  prof_frame = emu.add_machine_frame_notifier(function()
    local t = machine.time:as_double()
    on = t >= t0 and t < t1
    if t >= t1 and not done then
      done = true
      for k, v in pairs(counts) do print(string.format("PROF %04X %d", k << 4, v)) end
    end
  end)
end

local fields = {}
for _, port in pairs(machine.ioport.ports) do
  for name, f in pairs(port.fields) do fields[name] = f end
end

local keys = {}
for t, k in string.gmatch((os.getenv("DEMO_KEYS") or "") .. ";0:", "([%d%.]+):(.-);%f[%d]") do
  keys[#keys + 1] = { tonumber(t), k }
end
local snaps = {}
for t in string.gmatch(os.getenv("DEMO_SNAP") or "", "[%d%.]+") do snaps[#snaps + 1] = tonumber(t) end
local regs = {}
for t in string.gmatch(os.getenv("DEMO_REGS") or "", "[%d%.]+") do regs[#regs + 1] = tonumber(t) end

local SHIFT_LEAD = 0.05
local ki, si, ri, held, release_at, pending, press_at = 1, 1, 1, nil, 0, nil, 0
demo_frame = emu.add_machine_frame_notifier(function()
  local t = now()
  if pending and t > press_at then
    pending:set_value(1); table.insert(held, pending); pending = nil
  end
  if held and not pending and t > release_at then
    for _, f in ipairs(held) do f:set_value(0) end
    held = nil
  end
  local k = keys[ki]
  if not held and k and t > k[1] then
    local name, shift = k[2], false
    if name:sub(1, 6) == "Shift+" then name, shift = name:sub(7), true end
    local f = fields[name]
    if f then
      if shift then
        fields["Shift"]:set_value(1)
        held, pending, press_at = { fields["Shift"] }, f, t + SHIFT_LEAD
        release_at = press_at + 0.1
      else
        f:set_value(1); held = { f }; release_at = t + 0.1
      end
    else
      print("harness: no such key '" .. k[2] .. "'")
    end
    ki = ki + 1
  end
  if os.getenv("DEMO_HRGCHECK") and math.floor(t) % 5 == 0 and math.floor(t) ~= (hrg_last or -1) then
    hrg_last = math.floor(t)
    print(string.format("%10.6f DBG hrg good=%d bad=%d palette-outside-blank=%d", t, hrg_good, hrg_bad, pal_out))
  end
  local watch = os.getenv("DEMO_WATCH")   -- hex address of a byte; report its longest run unchanged
  if watch then
    local v = cpu.spaces["program"]:read_u8(tonumber(watch, 16))
    if v == (w_last or -1) then w_run = (w_run or 0) + 1 else w_run = 0 end
    w_last = v
    w_max = math.max(w_max or 0, w_run)
    local sec = math.floor(t / 5)
    if sec ~= (w_sec or sec) then
      print(string.format("%10.6f DBG stall max %d frames", t, w_max))
      w_max = 0
    end
    w_sec = sec
  end
  if snaps[si] and t > snaps[si] then machine.video:snapshot(); si = si + 1 end
  if regs[ri] and t > regs[ri] then
    local s = cpu.state
    print(string.format("%10.6f REGS PC=%04X SP=%04X I=%02X IFF1=%d IM=%d AF=%04X BC=%04X DE=%04X HL=%04X",
      t, s["PC"].value, s["SP"].value, s["I"].value, s["IFF1"].value, s["IM"].value,
      s["AF"].value, s["BC"].value, s["DE"].value, s["HL"].value))
    local mem = cpu.spaces["program"]
    print(string.format("%10.6f MEM bdos=%04X wboot=%04X", t, mem:read_u16(6), mem:read_u16(1)))
    for name, addr in string.gmatch(os.getenv("DEMO_PEEK") or "", "([%w_]+)=(%x+)") do
      print(string.format("%10.6f DBG %s=%04X", t, name, mem:read_u16(tonumber(addr, 16))))
    end
    local dump = os.getenv("DEMO_DUMP")
    if dump then
      local a, n = string.match(dump, "(%x+),(%d+)")
      a = tonumber(a, 16)
      local out = {}
      for i = 0, tonumber(n) - 1 do out[#out + 1] = string.format("%02X", mem:read_u8(a + i)) end
      print(string.format("%10.6f DBG dump %04X: %s", t, a, table.concat(out, " ")))
    end
    ri = ri + 1
  end
end)

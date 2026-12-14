-- cargoEarth/dashlive: the phone holder's click boxes and buttons, once the car with them is in the game.
--
-- * Hidden grid: the game draws every trigger box within a trigger's visibleDistance (0.15 m, set by
--   lua/common/jbeam/sections/events.lua) of where you aim, through everything. With 72 boxes over the phone that is
--   all of them. Each click box gets visibleDistance GRID_SEEN (2 mm), so only the box you aim at shows.
-- * Labels: the game writes a button's label beside it. Each button gets what it does on the screen shown (the
--   phone page says it through core.dashSides); a button with nothing to do has no label and is not drawn.
-- * Check: where the game put the boxes is compared with where the screen is. If they are off by more than
--   FIX_MIN the shift is kept per model (dash.setFix) and the car is rebuilt once with the boxes moved onto the
--   screen. beamng.log shows 'dash phone boxes:' with what was measured.
local M = {}

-- visibleDistance of a click box: drawn only when the aim is this close, so only the box aimed at shows. Not 0: the
-- game's aim test also goes by it, and at 0 an aimed box was found only now and then (its label flashed, clicks were
-- lost)
M.GRID_SEEN = 0.002
M.BUTTON_SEEN = 0.15     -- the game's own default, for a button that does something
M.FIX_MIN = 0.006        -- metres off before the boxes are moved
M.FIX_SPREAD = 0.02      -- corners that disagree more than this are not a plain shift: logged, not moved
M.FIX_TRIES = 3          -- moves per model and session at most
M.WAIT_S = 1.5           -- after the screen starts, before the car's triggers are touched

local cars = {}          -- car id -> { wait, set, checked, labels, labelsSet }
local tries = {}         -- model -> moves this session

local function v3(x, y, z) return { x = x, y = y, z = z } end
local function sub(a, b) return v3(a.x - b.x, a.y - b.y, a.z - b.z) end
local function add(a, b) return v3(a.x + b.x, a.y + b.y, a.z + b.z) end
local function mul(a, s) return v3(a.x * s, a.y * s, a.z * s) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
local function len(a) return math.sqrt(dot(a, a)) end
local function unit(a) local n = len(a) return n > 0 and mul(a, 1 / n) or a end
local function plain(p) if p then return v3(tonumber(p.x) or 0, tonumber(p.y) or 0, tonumber(p.z) or 0) end end
local function mm(p) return string.format('(%.0f, %.0f, %.0f) mm', p.x * 1000, p.y * 1000, p.z * 1000) end

-- a frame from three points: a, and unit axes along a->b, the normal, and the third
local function frame(a, b, c)
  local u1 = unit(sub(b, a))
  local u3 = unit(cross(sub(b, a), sub(c, a)))
  return { o = a, u1 = u1, u2 = cross(u3, u1), u3 = u3 }
end
local function toLocal(f, p) local d = sub(p, f.o) return v3(dot(d, f.u1), dot(d, f.u2), dot(d, f.u3)) end
local function fromLocal(f, l) return add(f.o, add(add(mul(f.u1, l.x), mul(f.u2, l.y)), mul(f.u3, l.z))) end
M.frame, M.toLocal, M.fromLocal = frame, toLocal, fromLocal

-- fix: the shift the car's boxes were built with; place: { centre, yaw, shape } of the phone it was built with (cars of
-- one model loaded before a check or a nudge keep the older ones)
-- labels: what the buttons did before the car was respawned (the page says it again in a moment)
function M.started(id, fix, labels, place)
  if id then cars[id] = { wait = M.WAIT_S, fix = fix, labels = labels, place = place } end
end
function M.drop(id) if id then cars[id] = nil end end
function M.forget() cars, tries = {}, {} end
-- a car still waiting for its triggers to be set, or the player's car (player: its id) to be checked
function M.busy(player)
  for id, c in pairs(cars) do
    if not (c.set and c.labelsSet) or (id == player and not c.checked) then return true end
  end
  return false
end
function M.setLabels(id, labels)
  local c = id and cars[id]
  if c then c.labels, c.labelsSet = labels, false end
end

-- the car's Cargo Earth triggers by name: { cep_1_1 = trigger object, ... }, and the car's vdata
function M.triggersOf(veh, vdata)
  local out = {}
  if not veh or type(vdata) ~= 'table' or type(vdata.triggers) ~= 'table' then return out end
  for t, row in pairs(vdata.triggers) do
    local name = type(row) == 'table' and (row.name or row.id)
    if type(name) == 'string' and (name:find('^cep_') or name:find('^ceb_')) then
      local ok, o = pcall(function() return veh:getTrigger(t) end)
      if ok and o then out[name] = o end
    end
  end
  return out
end

local function setField(o, k, v) pcall(function() o[k] = v end) end

-- 72 boxes drawn only when aimed at
function M.hideGrid(trig)
  local n = 0
  for name, o in pairs(trig) do
    if name:find('^cep_') then setField(o, 'visibleDistance', M.GRID_SEEN) n = n + 1 end
  end
  return n
end

-- each button's label: what it does now, or nothing (and then it is not drawn)
function M.applyLabels(trig, labels)
  local dash = require('cargoEarth/dash')
  for _, b in ipairs(dash.BUTTONS) do
    local o = trig['ceb_' .. b.id]
    if o then
      local l = type(labels) == 'table' and labels[b.id] or nil
      setField(o, 'label', l or '')
      setField(o, 'visibleDistance', l and M.BUTTON_SEEN or M.GRID_SEEN)
    end
  end
end

-- Where the boxes are against where they should be, in jbeam coordinates. nodes: name -> { jbeam = pos, world = pos }
-- for the spot's three frame nodes; boxes: name -> world centre. Returns the mean shift (jbeam) and how far the
-- corners disagree, or nil.
function M.measure(spot, centre, yaw, nodes, boxes, shape)
  local dash = require('cargoEarth/dash')
  local r, x, y = nodes[spot.ref.name], nodes[spot.x.name], nodes[spot.y.name]
  if not (r and x and y) then return nil end
  local fj, fw = frame(r.jbeam, x.jbeam, y.jbeam), frame(r.world, x.world, y.world)
  local sum, list = v3(0, 0, 0), {}
  local d = dash.dims(shape)
  local corners = { { 1, 1 }, { d.cols, 1 }, { 1, d.rows }, { d.cols, d.rows } }
  for _, c in ipairs(corners) do
    local at = boxes['cep_' .. c[1] .. '_' .. c[2]]
    if at then
      -- where the box should be (the screen cell itself, whatever fix it was built with) and where it is, in jbeam:
      -- the difference is what the fix still has to take away
      local want = dash.cellCentre(centre, yaw, c[1], c[2], d.shape)
      local is = fromLocal(fj, toLocal(fw, at))
      local off = sub(is, want)
      list[#list + 1] = off
      sum = add(sum, off)
    end
  end
  if #list == 0 then return nil end
  local mean = mul(sum, 1 / #list)
  local spread = 0
  for _, o in ipairs(list) do spread = math.max(spread, len(sub(o, mean))) end
  return mean, spread
end

-- the game's car: nodes and boxes where they are now
local function readCar(id, veh, vdata, spot, trig)
  local wanted = { [spot.ref.name] = true, [spot.x.name] = true, [spot.y.name] = true }
  local nodes = {}
  local base = plain(veh:getPosition())
  for cid, n in pairs(type(vdata.nodes) == 'table' and vdata.nodes or {}) do
    if type(n) == 'table' and wanted[n.name] and n.pos then
      local ok, p = pcall(function() return veh:getNodePosition(n.cid or cid) end)
      p = ok and plain(p)
      if p then
        -- the game gives node positions from the car's position
        nodes[n.name] = { jbeam = plain(n.pos), world = add(base, p) }
      end
    end
  end
  local boxes = {}
  for name, o in pairs(trig) do
    if name:find('^cep_') then
      local ok, p = pcall(function() return o:getCenter() end)
      if ok and p then boxes[name] = plain(p) end
    end
  end
  return nodes, boxes
end

-- Checks the player's car once its triggers are live. rebuild(model): moves the boxes (core's dash rebuild).
function M.check(id, veh, vdata, model, rebuild, built, place)
  local dash = require('cargoEarth/dash')
  local spot = dash.spot(model)
  if not spot then return 'no spot' end
  local trig = M.triggersOf(veh, vdata)
  local nodes, boxes = readCar(id, veh, vdata, spot, trig)
  local centre, yaw, shape
  if type(place) == 'table' and place.centre and place.yaw then centre, yaw, shape = place.centre, place.yaw, place.shape
  else centre, yaw = dash.placement(spot, dash.nudgeOf(model)) end
  local fix = built or dash.fixOf(model)
  local off, spread = M.measure(spot, centre, yaw, nodes, boxes, shape)
  if not off then return 'not measured' end
  log('I', 'cargoEarth', string.format('dash phone boxes: %s off the screen (corners within %.0f mm), fix was %s',
    mm(off), spread * 1000, mm(fix)))
  if len(off) < M.FIX_MIN then return 'ok' end
  if spread > M.FIX_SPREAD or len(off) > dash.FIX_MAX then return 'not a shift' end
  if (tries[model] or 0) >= M.FIX_TRIES then return 'gave up' end
  tries[model] = (tries[model] or 0) + 1
  dash.setFix(model, sub(fix, off))
  if rebuild then rebuild(id) end
  return 'moved'
end

-- from core. player: the player's car id; model: its model; rebuild(id) moves that car's boxes; moving(): true while
-- the phone is about to be moved or the car is busy (no check then: the car is not where the settings say)
function M.tick(dt, player, model, rebuild, moving)
  for id, c in pairs(cars) do
    c.wait = c.wait - (dt or 0)
    if c.wait <= 0 then
      local veh = getObjectByID and getObjectByID(id)
      local vd = veh and core_vehicle_manager and core_vehicle_manager.getVehicleData(id)
      local vdata = vd and vd.vdata
      if not vdata then
        cars[id] = nil
      else
        local trig
        if not c.set or not c.labelsSet then trig = M.triggersOf(veh, vdata) end
        if not c.set then
          local n = M.hideGrid(trig)
          c.set = n > 0
          if not c.set then c.wait = 2 end
        end
        if c.set and not c.labelsSet then M.applyLabels(trig, c.labels) c.labelsSet = true end
        -- the game moves trigger boxes only while its trigger system runs (aiming in the cabin)
        local live = VehicleTrigger and VehicleTrigger.enabled
        if c.set and not c.checked and id == player and model and live and not (moving and moving()) then
          local ok, why = pcall(M.check, id, veh, vdata, model, rebuild, c.fix, c.place)
          c.checked = true
          if not ok then log('W', 'cargoEarth', 'dash phone boxes: ' .. tostring(why)) end
        end
      end
    end
  end
end

return M

-- cargoEarth/dash: the phone on the dashboard of any car, for cockpit and VR play.
--
-- The phone is a car part made for the car it goes in, "Cargo Earth phone" (cargo_earth_phone_auto). It has a phone
-- mesh on the dash, turned to face the driver's head, that shows the full phone app as its texture
-- (vehicles/common/cargo_earth_phone/phone.html, run by lua/vehicle/controller/cargoEarthPhone.lua). A grid of the
-- car's own cockpit triggers covers the screen, so you press it by pointing a VR controller and pulling its trigger,
-- or by clicking it.
--
-- No car has a slot for it, and no file describes it. While the switch in Settings > Phone on the dashboard is on,
-- this module steps into the game's jbeam part lookup (lua/common/jbeam/io.lua, wrapped by install()):
--   * every car's main part gets one more slot, "cargo_earth_phone", empty by default;
--   * the part for it is built here, for the car's model, from a spot measured on that car (findSpot: the driver's
--     head from the car's driver camera, the dash from its nodes) plus the player's nudges.
-- Only a car whose parts tree chooses the part gets it: the player's car, which the game side (core.lua) respawns with
-- it. Traffic cars never do. Once fitted, it is in the car's config, so BeamNG keeps it through its own respawns.
-- The game stays in charge of everything else (flexbody, triggers, controller), exactly as for a part from a file.
local M = {}
local cfg_on -- set below: is the switch on
-- Nothing is added to any car until the player has chosen Career or Free play (Jan, 2026-12-04: the mod stays out of
-- the game before that). core.lua sets it every frame.
local ready = false
function M.setReady(on)
  local was = ready
  ready = on and true or false
  return was ~= ready
end
function M.isReady() return ready end

M.PART = 'cargo_earth_phone_auto'
M.SLOT = 'cargo_earth_phone'
M.FILE = '/settings/cargoEarth/dash.json'
M.SPOT_VERSION = 2                     -- bump when findSpot changes, so saved spots are measured again
M.COLS, M.ROWS = 6, 12
M.SCREEN_W = 0.100                     -- must match tools/make-phone-mesh.py
M.SCREEN_H = 0.100 * 560 / 290
-- The phone's shape (Settings › Dash phone shape): 'tall' (portrait) or 'land' (landscape, the same phone turned on
-- its side: the screen 19 cm wide and 10 cm high, the page 560 x 290, the click grid 12 across and 6 down).
-- Keep the same as tools/make-dash-phone.py (the meshes are cargo_earth_phone_body<suffix> and
-- cargo_earth_phone_land_body<suffix>).
M.SHAPES = {
  tall = { w = M.SCREEN_W, h = M.SCREEN_H, cols = 6, rows = 12, px = 580, py = 1120, mesh = 'cargo_earth_phone' },
  land = { w = M.SCREEN_H, h = M.SCREEN_W, cols = 12, rows = 6, px = 1120, py = 580, mesh = 'cargo_earth_phone_land' },
}
M.DEPTH = 0.012                        -- how thick each button beside the phone is
-- The click grid lies inside the phone, just behind the screen glass (the screen is at 0, the case's front at
-- -0.5 mm): the screen hides the boxes, so the grid no longer sits in front of what the phone shows. A press finds the
-- box through the screen all the same (the game's trigger ray only looks at triggers).
M.GRID_DEPTH, M.GRID_Y = 0.003, -0.0025
M.YAW_STEP, M.YAW_MAX = 5, 70          -- the meshes come turned in 5 degree steps (tools/make-dash-phone.py)
M.NUDGE_STEP, M.NUDGE_MAX = 0.01, 0.25 -- metres per press, and the most a nudge moves the phone
-- the triggers2 header every stock car uses (e.g. vehicles/pigeon/pigeon_interior.jbeam)
M.TRIGGER_HEADER = { 'id', 'idRef:', 'idX:', 'idY:', 'type', 'size', 'baseRotation', 'rotation', 'translation', 'baseTranslation' }
M.OLD_RENDERER = 'cargoEarthDashPhone' -- the old floating picture's scene object

local cfgShape -- set below: the shape in the settings
-- a shape's sizes (see M.SHAPES), with .shape and .land; no shape given: the one in the settings
function M.dims(shape)
  shape = M.SHAPES[shape] and shape or (cfgShape and cfgShape()) or 'tall'
  local d = M.SHAPES[shape]
  return { w = d.w, h = d.h, cols = d.cols, rows = d.rows, px = d.px, py = d.py, mesh = d.mesh, shape = shape,
    land = shape == 'land' }
end

------------------------------------------------------------------------------------------ small vector helpers

local function v3(x, y, z) return { x = x, y = y, z = z } end
local function sub(a, b) return v3(a.x - b.x, a.y - b.y, a.z - b.z) end
local function add(a, b) return v3(a.x + b.x, a.y + b.y, a.z + b.z) end
local function mul(a, s) return v3(a.x * s, a.y * s, a.z * s) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
local function len(a) return math.sqrt(dot(a, a)) end
local function unit(a) local n = len(a) return n > 0 and mul(a, 1 / n) or a end
local function round(x, d) local m = 10 ^ (d or 4) return math.floor(x * m + 0.5) / m end
local function pos(p)
  local t = type(p)
  if t ~= 'table' and t ~= 'cdata' and t ~= 'userdata' then return nil end -- the game's vec3 is cdata
  local ok, x, y, z = pcall(function()
    if t == 'table' then return tonumber(p.x or p[1]), tonumber(p.y or p[2]), tonumber(p.z or p[3]) end
    return tonumber(p.x), tonumber(p.y), tonumber(p.z)
  end)
  if not ok then return nil end
  if x and y and z and x == x and y == y and z == z then return v3(x, y, z) end
end
M.vec = { sub = sub, add = add, dot = dot, cross = cross, len = len, unit = unit }

-- turns p about the vertical by deg degrees (positive: +y toward -x), like tools/make-phone-mesh.py
local function turn(p, deg)
  local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
  return v3(p.x * c - p.y * s, p.x * s + p.y * c, p.z)
end
M.turn = turn

------------------------------------------------------------------------------------------ measuring a car

-- The driver's head (jbeam coordinates: the car faces -y, z is up, +x is the driver's left) from the car's processed
-- jbeam data (core_vehicle_manager.getVehicleData(id).vdata), and the node the driver camera rides on, if any.
function M.eyeOf(vdata)
  local cams = type(vdata) == 'table' and type(vdata.cameras) == 'table' and vdata.cameras or {}
  local nodes = type(vdata) == 'table' and type(vdata.nodes) == 'table' and vdata.nodes or {}
  local function fromNode(id) local n = id ~= nil and nodes[id] return n and pos(n.pos) end
  local occ = type(cams.occupant) == 'table' and cams.occupant or {}
  local onboard = type(cams.onboard) == 'table' and cams.onboard or {}
  local candidates = {}
  local function consider(c) if type(c) == 'table' then candidates[#candidates + 1] = c end end
  -- the occupant seat the driver sits in (BeamNG 0.38+), then the older driver camera; never the hood camera
  local seats = {}
  for id, c in pairs(occ) do if type(c) == 'table' and c.defaultPermissionMode == 'driver' then seats[#seats + 1] = tostring(id) end end
  table.sort(seats)
  for _, id in ipairs(seats) do consider(occ[id]) end
  consider(occ.driver)
  consider(cams.driver)
  for _, c in pairs(onboard) do if type(c) == 'table' and c.name == 'driver' then consider(c) end end
  local rest = {}
  for id in pairs(occ) do rest[#rest + 1] = tostring(id) end
  table.sort(rest)
  for _, id in ipairs(rest) do consider(occ[id]) end
  for _, c in ipairs(candidates) do
    local p = fromNode(c.camNodeID) or pos(c)
    if p then return p, c.camNodeID end
  end
end

-- a node's groups as a sorted list of names. While the car loads, n.group is a list (or, after the game's group
-- pass, a table keyed by group number); once it has loaded the game deletes it, and only n.firstGroup is left, which
-- names the node's first group through vdata.groups (name -> number).
local function groupsOf(n, byNumber)
  local groups = {}
  if type(n.group) == 'string' and n.group ~= '' then groups[1] = n.group
  elseif type(n.group) == 'table' then
    for _, g in pairs(n.group) do if type(g) == 'string' and g ~= '' then groups[#groups + 1] = g end end
    table.sort(groups)
  elseif byNumber and n.firstGroup ~= nil and byNumber[n.firstGroup] then
    groups[1] = byNumber[n.firstGroup]
  end
  return groups
end

-- The car's named nodes as a plain list: { name, pos, groups = { name, ... } }, leaving out the camera's own node.
-- vdata: the loaded car (core_vehicle_manager.getVehicleData(id).vdata) or the car while it loads.
function M.nodesOf(vdata, skip)
  local out = {}
  local byNumber = {}
  if type(vdata) == 'table' and type(vdata.groups) == 'table' then
    for name, num in pairs(vdata.groups) do if type(name) == 'string' then byNumber[num] = name end end
  end
  for id, n in pairs(type(vdata) == 'table' and type(vdata.nodes) == 'table' and vdata.nodes or {}) do
    local name = type(n) == 'table' and (type(n.name) == 'string' and n.name or type(id) == 'string' and id) or nil
    local p = name and (skip == nil or (id ~= skip and n.cid ~= skip)) and pos(n.pos)
    if p then out[#out + 1] = { name = name, pos = p, groups = groupsOf(n, byNumber) } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- The nodes of cars as they loaded, with all their groups (the loaded car keeps only each node's first group).
-- Filled from the game's onJbeamLoadingPhase2 hook, for the last few cars, while the switch is on.
M.KEEP_LOADED = 6
local loaded, loadedOrder = {}, {}
function M.captureLoading(objID, vehicle)
  if objID == nil then return end
  -- whatever was kept for this car no longer describes it, even when nothing new is kept
  M.dropLoaded(objID)
  if not ready or not cfg_on() or type(vehicle) ~= 'table' then return end
  local nodes = M.nodesOf(vehicle)
  if #nodes == 0 then return end
  if not loaded[objID] then loadedOrder[#loadedOrder + 1] = objID end
  loaded[objID] = { model = vehicle.model, nodes = nodes }
  while #loadedOrder > M.KEEP_LOADED do loaded[table.remove(loadedOrder, 1)] = nil end
end
-- the nodes car id had when it loaded (nil when it loaded from the game's cache, before the switch, or is another model)
function M.loadedNodes(objID, model, skipName)
  local l = loaded[objID]
  if not l or (model and l.model and l.model ~= model) then return nil end
  if not skipName then return l.nodes end
  local out = {}
  for _, n in ipairs(l.nodes) do if n.name ~= skipName then out[#out + 1] = n end end
  return out
end
function M.dropLoaded(objID)
  if loaded[objID] == nil then return end
  loaded[objID] = nil
  for i, id in ipairs(loadedOrder) do if id == objID then table.remove(loadedOrder, i) break end end
end
function M.forgetLoaded() loaded, loadedOrder = {}, {} end

local function quantYaw(deg)
  local q = math.floor(deg / M.YAW_STEP + 0.5) * M.YAW_STEP
  return math.max(-M.YAW_MAX, math.min(M.YAW_MAX, q))
end

-- degrees to turn the phone's face (+y at 0) toward the eyes, about the vertical, in the meshes' steps
function M.yaw(centre, eye)
  local d = sub(eye, centre)
  return quantYaw(math.deg((math.atan2 or math.atan)(-d.x, d.y)))
end

local DASH_WORDS = { 'dash' }
local OTHER_WORDS = { 'windshield', 'windscreen', 'glass', 'window', 'hood', 'bonnet', 'shifter', 'gearbox', 'steer',
  'seat', 'wiper', 'mirror', 'door', 'occupant' }
-- true when any of the node groups has one of the words in its name
local function hasWord(groups, words)
  for _, g in ipairs(groups or {}) do
    local low = g:lower()
    for _, w in ipairs(words) do if low:find(w, 1, true) then return true end end
  end
  return false
end

-- Where on the dash the phone stands: 'middle' (in front of the driver, toward the middle of the car) or 'wheel'
-- (straight ahead of the driver, above the gauges behind the steering wheel)
M.WHERE = { middle = true, wheel = true }
local function whereOf(w) return M.WHERE[w] and w or 'middle' end

-- Where the phone goes in a car: in front of the driver, toward the middle of the car (so left- and right-hand drive
-- both work), or straight ahead of the driver behind the wheel (where = 'wheel'), standing on the dash near its back
-- edge, below the driver's eyes. nodes: M.nodesOf, eye: M.eyeOf.
-- Returns spot = { v, where, eye, centre, group, ref, x, y } (ref/x/y: { name, pos }, the click grid's frame) or nil, why.
function M.findSpot(nodes, eye, where)
  eye = pos(eye)
  where = whereOf(where)
  if not eye then return nil, 'No driver camera.' end
  local x0 = where == 'wheel' and eye.x or eye.x * 0.15
  local function around(width, keep)
    local out = {}
    for _, n in ipairs(nodes) do
      local p = n.pos
      if math.abs(p.x - x0) < width and p.y < eye.y - 0.25 and p.y > eye.y - 1.1
        and p.z < eye.z - 0.05 and p.z > eye.z - 0.65 and keep(n) then out[#out + 1] = n end
    end
    return out
  end
  -- the dashboard's own nodes when the car names them so (most do: <model>_dash), else anything that is not glass,
  -- the hood, the gear lever, the steering or a seat
  local dashNamed = function(n) return hasWord(n.groups, DASH_WORDS) end
  local notOther = function(n) return not hasWord(n.groups, OTHER_WORDS) end
  local dash = around(0.3, dashNamed)
  if #dash < 2 then
    dash = around(0.2, notOther)
    if #dash < 3 then dash = around(0.3, notOther) end
  end
  if #dash < 2 then return nil, 'Dashboard not found.' end
  local top = -math.huge
  for _, n in ipairs(dash) do top = math.max(top, n.pos.z) end
  local back = -math.huge
  for _, n in ipairs(dash) do if n.pos.z >= top - 0.1 then back = math.max(back, n.pos.y) end end
  local centre = v3(x0,
    math.max(eye.y - 0.75, math.min(eye.y - 0.4, back + 0.027)),
    math.min(top + 0.08, eye.z - 0.12))

  -- the node group the phone hangs on: the one with most nodes near it
  local count, near = {}, {}
  for _, n in ipairs(nodes) do
    if len(sub(n.pos, centre)) < 0.45 and #n.groups > 0 then
      near[#near + 1] = n
      for _, g in ipairs(n.groups) do count[g] = (count[g] or 0) + 1 end
    end
  end
  local group
  local function better(g, c)
    if not group then return true end
    local d, dg = hasWord({ g }, DASH_WORDS), hasWord({ group }, DASH_WORDS)
    if d ~= dg then return d end
    return c > count[group] or (c == count[group] and g < group)
  end
  for g, c in pairs(count) do
    if not hasWord({ g }, OTHER_WORDS) and better(g, c) then group = g end
  end
  if not group then return nil, 'Dashboard not found.' end
  local members = {}
  for _, n in ipairs(nodes) do
    for _, g in ipairs(n.groups) do if g == group then members[#members + 1] = n break end end
  end
  -- the click grid's frame: three nodes of that group, one near the phone, one across the car from it, one off that line
  local ref
  for _, n in ipairs(members) do
    if not ref or len(sub(n.pos, centre)) < len(sub(ref.pos, centre)) then ref = n end
  end
  local xn, xScore
  for _, n in ipairs(members) do
    local d = sub(n.pos, ref.pos)
    local l = len(d)
    if l > 0.08 and l < 0.9 then
      local s = math.abs(d.x) / l
      if not xScore or s > xScore + 1e-9 then xn, xScore = n, s end
    end
  end
  if not xn then return nil, 'Dashboard not found.' end
  local xdir = unit(sub(xn.pos, ref.pos))
  local yn, yScore
  for _, n in ipairs(members) do
    local d = sub(n.pos, ref.pos)
    local l = len(d)
    if l > 0.05 and l < 0.9 and n ~= xn then
      local s = len(cross(mul(d, 1 / l), xdir))
      if not yScore or s > yScore + 1e-9 then yn, yScore = n, s end
    end
  end
  if not yn or yScore < 0.3 then return nil, 'Dashboard not found.' end
  local function keep(n) return { name = n.name, pos = n.pos } end
  return { v = M.SPOT_VERSION, where = where, eye = eye, centre = centre, group = group, ref = keep(ref), x = keep(xn),
    y = keep(yn) }
end

------------------------------------------------------------------------------------------ the part

local function clampNudge(n)
  local out = {}
  for _, k in ipairs({ 'x', 'y', 'z' }) do
    local v = tonumber(type(n) == 'table' and n[k]) or 0
    out[k] = math.max(-M.NUDGE_MAX, math.min(M.NUDGE_MAX, v))
  end
  return out
end

function M.meshSuffix(yaw)
  return '_y' .. (yaw < 0 and 'm' or 'p') .. math.floor(math.abs(yaw) + 0.5)
end

-- where the phone's screen is: its middle and how far it is turned
function M.placement(spot, nudge)
  local n = clampNudge(nudge)
  local centre = add(spot.centre, n)
  return centre, M.yaw(centre, spot.eye)
end

function M.cellCentre(centre, yaw, col, row, shape)
  local d = M.dims(shape)
  local cw, ch = d.w / d.cols, d.h / d.rows
  -- seen by the driver, +x is on the left: the page's left edge (column 1) is at +x; just behind the screen
  return add(centre, turn(v3(d.w / 2 - (col - 0.5) * cw, M.GRID_Y, d.h / 2 - (row - 0.5) * ch), yaw))
end

-- How the game turns a box trigger. It does not lay the box along the trigger's three nodes as they are: it points the
-- box's local y along the frame's normal (quatFromDir, world up), turns it about that normal to the frame's "up", then
-- applies baseRotation (game Lua mirror of the engine: lua/ge/extensions/core/vehicle/triggerLabelPlacement.lua).
-- The quaternions below follow the game's own conventions (lua/common/mathlib.lua), written out here so the turn can
-- be worked out while the part is built.
local function qmul(a, b)
  return { x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, y = a.w * b.y + a.y * b.w + a.z * b.x - a.x * b.z,
    z = a.w * b.z + a.z * b.w + a.x * b.y - a.y * b.x, w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z }
end
local function qrot(q, v)
  local qv = mul(cross(q, v), 2)
  return add(sub(v, mul(qv, q.w)), cross(q, qv))
end
local function qeuler(x, y, z)
  x, y, z = x * 0.5, y * 0.5, z * 0.5
  local sx, cx, sy, cy, sz, cz = math.sin(x), math.cos(x), math.sin(y), math.cos(y), math.sin(z), math.cos(z)
  local cycz, sysz, sycz, cysz = cy * cz, sy * sz, sy * cz, cy * sz
  return { x = cycz * sx + sysz * cx, y = sycz * cx + cysz * sx, z = cysz * cx - sycz * sx, w = cycz * cx - sysz * sx }
end
local function qdir(dir)
  local d = unit(dir)
  local up = v3(0, 0, 1)
  if math.abs(dot(d, up)) > 0.9999 then d = unit(add(d, v3(1e-5, 0, 0))) end
  local r0 = unit(cross(d, up))
  local r2 = unit(cross(r0, d))
  local m = { [0] = { [0] = r0.x, r0.y, r0.z }, { [0] = d.x, d.y, d.z }, { [0] = r2.x, r2.y, r2.z } }
  local q = {}
  local trace = m[0][0] + m[1][1] + m[2][2]
  if trace > 0 then
    local s = math.sqrt(trace + 1)
    q.w = s * 0.5
    s = 0.5 / s
    q.x, q.y, q.z = (m[2][1] - m[1][2]) * s, (m[0][2] - m[2][0]) * s, (m[1][0] - m[0][1]) * s
  else
    local i = 0
    if m[1][1] > m[0][0] then i = 1 end
    if m[2][2] > m[i][i] then i = 2 end
    local j, k = (i + 1) % 3, (i + 2) % 3
    local c = { [0] = 0, 0, 0 }
    local s = math.sqrt((m[i][i] - m[j][j]) - (m[k][k] - 1))
    c[i] = s * 0.5
    s = 0.5 / s
    c[j] = (m[j][i] + m[i][j]) * s
    c[k] = (m[k][i] + m[i][k]) * s
    q.w = (m[k][j] - m[j][k]) * s
    q.x, q.y, q.z = c[0], c[1], c[2]
  end
  local n = math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
  return { x = q.x / n, y = q.y / n, z = q.z / n, w = q.w / n }
end

-- the box's own x, y and z axes, in jbeam coordinates, for a trigger on the spot's three nodes turned by
-- baseRotation b (radians)
function M.boxAxes(spot, b)
  local o = spot.ref.pos
  local xa = unit(sub(spot.x.pos, o))
  local za = unit(cross(sub(spot.y.pos, o), xa))
  local camUp = unit(mul(cross(za, xa), -1))
  local q = qdir(za)
  local rup = qrot(q, v3(0, 0, 1))
  local autoYaw = (math.atan2 or math.atan)(dot(rup, xa), dot(rup, camUp))
  q = qmul(qeuler(0, autoYaw + b.y, 0), q)
  q = qmul(qeuler(0, 0, -b.z), q)
  q = qmul(qeuler(-b.x, 0, 0), q)
  return qrot(q, v3(1, 0, 0)), qrot(q, v3(0, 1, 0)), qrot(q, v3(0, 0, 1))
end

-- The baseRotation (degrees, as a jbeam row holds it) that lays the boxes flat on the phone turned by yaw: the box's
-- x across the screen, its z up it. Found by search, since the game's turn is a chain of three; err is how far off
-- (0 when exact).
function M.boxTurn(spot, yaw)
  local across, up = turn(v3(1, 0, 0), yaw), v3(0, 0, 1)
  local function cost(b)
    local bx, _, bz = M.boxAxes(spot, b)
    return (1 - dot(bx, across)) + (1 - dot(bz, up))
  end
  local best, bestCost
  local step = math.pi / 6
  for i = -6, 5 do
    for j = -6, 5 do
      for k = -6, 5 do
        local b = { x = i * step, y = j * step, z = k * step }
        local c = cost(b)
        if not bestCost or c < bestCost then best, bestCost = b, c end
      end
    end
  end
  while step > 1e-5 do
    local moved = false
    for _, axis in ipairs({ 'x', 'y', 'z' }) do
      for _, d in ipairs({ step, -step }) do
        local b = { x = best.x, y = best.y, z = best.z }
        b[axis] = b[axis] + d
        local c = cost(b)
        if c < bestCost - 1e-12 then best, bestCost, moved = b, c, true end
      end
    end
    if not moved then step = step / 2 end
  end
  return { x = round(math.deg(best.x), 3), y = round(math.deg(best.y), 3), z = round(math.deg(best.z), 3) }, bestCost
end

-- A box w wide and h high on the phone: { x = across, y = through, z = up }, for boxes turned by boxTurn.
-- With no size: one cell of the click grid, the whole cell (no gaps to miss between) and thin.
function M.boxSize(w, h, shape)
  if not w then
    local d = M.dims(shape)
    return { x = d.w / d.cols, y = M.GRID_DEPTH, z = d.h / d.rows }
  end
  return { x = w, y = M.DEPTH, z = h }
end

-- Six buttons beside the phone, three on each side, and four below it. side: 'left' or 'right' as the driver sees it
-- (slot 1 at the top), or 'bottom' (slot 1 on the left): the bottom row switches the phone's tabs (Work, Map, Radio,
-- Menu) like the bar at the foot of the screen.
-- What each does changes with the screen the phone shows (the phone app's sideButtons: on Work Accept and Decline, on
-- Radio Play and the next station, on Map zoom and routes), and its label in the cabin says so (dashlive). The
-- car's controller (lua/vehicle/controller/cargoEarthPhone.lua) hands a press to the page; the game shows the button's
-- current meaning when you point at it (core.onVehicleTriggerActionLabel). Keep the ids the same as
-- tools/make-dash-phone.py and the phone app's SIDE_SLOTS.
M.BUTTONS = {
  { id = 'l1', label = '', side = 'left', slot = 1 },
  { id = 'l2', label = '', side = 'left', slot = 2 },
  { id = 'l3', label = '', side = 'left', slot = 3 },
  { id = 'r1', label = '', side = 'right', slot = 1 },
  { id = 'r2', label = '', side = 'right', slot = 2 },
  { id = 'r3', label = '', side = 'right', slot = 3 },
  { id = 'b1', label = '', side = 'bottom', slot = 1 },
  { id = 'b2', label = '', side = 'bottom', slot = 2 },
  { id = 'b3', label = '', side = 'bottom', slot = 3 },
  { id = 'b4', label = '', side = 'bottom', slot = 4 },
}
-- The game writes a button's label beside it in the cabin. It starts empty: the car sets each label to what the
-- button does on the screen shown (dashlive.setLabels, from the phone page through core.dashSides).
M.GRID_COLOR = { 1, 1, 1, 0.03 }
M.BUTTON_COLOR = { 0.91, 0.27, 0.17, 0.55 }
M.FIX_MAX = 0.25
-- a fix as { x, y, z } within FIX_MAX of nothing, or none
function M.cleanFix(f)
  local p = pos(f)
  if not p or len(p) > M.FIX_MAX then return v3(0, 0, 0) end
  return p
end
function M.isButton(id)
  for _, b in ipairs(M.BUTTONS) do if b.id == id then return true end end
  return false
end
M.BUTTON_W, M.BUTTON_H, M.BUTTON_GAP = 0.030, 0.045, 0.012
M.RIM = 0.006                           -- the phone's rim around the screen
-- the bottom row spans the phone and the side buttons, four across
M.BOTTOM_H = 0.030
M.BOTTOM_SPAN = M.SCREEN_W + 2 * (M.RIM + M.BUTTON_GAP + M.BUTTON_W)
M.BOTTOM_W = (M.BOTTOM_SPAN - 3 * M.BUTTON_GAP) / 4
-- The buttons' sizes for a shape: { w, h (side buttons), bw, span (bottom row) }. On a landscape phone the three side
-- buttons are shorter, so they stay beside the 10 cm high phone (its rim included); the bottom row spans its width.
function M.buttonDims(shape)
  local d = M.dims(shape)
  local h = math.min(M.BUTTON_H, (d.h + 2 * M.RIM - 2 * M.BUTTON_GAP) / 3)
  local span = d.w + 2 * (M.RIM + M.BUTTON_GAP + M.BUTTON_W)
  return { w = M.BUTTON_W, h = h, bw = (span - 3 * M.BUTTON_GAP) / 4, span = span, land = d.land }
end
function M.buttonAction(id) return 'cargoEarthButton_' .. id end
function M.buttonSize(b, shape)
  local bd = M.buttonDims(shape)
  if b.side == 'bottom' then return M.boxSize(bd.bw, M.BOTTOM_H) end
  return M.boxSize(bd.w, bd.h)
end
function M.buttonCentre(centre, yaw, b, shape)
  local d, bd = M.dims(shape), M.buttonDims(shape)
  if b.side == 'bottom' then
    local x = bd.span / 2 - bd.bw / 2 - (b.slot - 1) * (bd.bw + M.BUTTON_GAP)   -- slot 1 on the left
    local z = -(d.h / 2 + M.RIM + M.BUTTON_GAP + M.BOTTOM_H / 2)
    return add(centre, turn(v3(x, 0.004, z), yaw))
  end
  local x = d.w / 2 + M.RIM + M.BUTTON_GAP + bd.w / 2   -- past the phone's rim
  -- portrait: from the screen's top edge (as before); landscape: from the rim's, so all three fit beside it
  local top = d.h / 2 + (bd.land and M.RIM or 0)
  local z = top - bd.h / 2 - (b.slot - 1) * (bd.h + M.BUTTON_GAP)
  return add(centre, turn(v3(b.side == 'left' and x or -x, 0.004, z), yaw))
end

local function xyz(p) return { x = round(p.x, 4), y = round(p.y, 4), z = round(p.z, 4) } end

function M.action(col, row) return 'cargoEarthTap_' .. col .. '_' .. row end

-- The part as a jbeam file would hold it (the game's own loader turns it into a car part).
-- fix: where the game put the click boxes compared with the screen, measured in the car (cargoEarth/dashlive.lua),
-- as a shift in jbeam coordinates that moves the boxes and the buttons (not the phone) onto the screen.
function M.buildPart(spot, nudge, fix, shape)
  local centre, yaw = M.placement(spot, nudge)
  local d = M.dims(shape)
  shape = d.shape
  fix = M.cleanFix(fix)
  local function at(p) return xyz(add(p, fix)) end
  local suffix = M.meshSuffix(yaw)
  local size = M.boxSize(nil, nil, shape)
  local rot = M.boxTurn(spot, yaw)
  -- The game keeps only the first part's header when it merges a section from several parts, and reads every other
  -- part's rows in that order (lua/common/jbeam/slotSystem.lua unifyParts), so this must be the cars' own header.
  local triggers = { M.TRIGGER_HEADER }
  local links = { { 'triggerId:triggers2', 'triggerInput', 'inputAction' } }
  for row = 1, d.rows do
    for col = 1, d.cols do
      local id = 'cep_' .. col .. '_' .. row
      triggers[#triggers + 1] = { id, spot.ref.name, spot.x.name, spot.y.name, 'box', size,
        rot, { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 },
        -- the box's middle in jbeam coordinates: the game turns it into the trigger's own frame
        -- (lua/common/jbeam/sections/events.lua)
        -- nearly clear; the game draws a box only when it is aimed at (dashlive sets each box's visibleDistance to 0)
        { baseTranslationGlobal = at(M.cellCentre(centre, yaw, col, row, shape)), color = M.GRID_COLOR } }
      links[#links + 1] = { id, 'action0', M.action(col, row) }
    end
  end
  for _, b in ipairs(M.BUTTONS) do
    local id = 'ceb_' .. b.id
    triggers[#triggers + 1] = { id, spot.ref.name, spot.x.name, spot.y.name, 'box', M.buttonSize(b, shape),
      rot, { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 },
      { baseTranslationGlobal = at(M.buttonCentre(centre, yaw, b, shape)), color = M.BUTTON_COLOR, label = b.label } }
    links[#links + 1] = { id, 'action0', M.buttonAction(b.id) }
  end
  local at = { pos = xyz(centre) }
  return {
    partName = M.PART,
    slotType = M.SLOT,
    information = { authors = 'Cargo Earth', name = 'Cargo Earth phone', value = 0 },
    flexbodies = {
      { 'mesh', '[group]:', 'nonFlexMaterials' },
      { d.mesh .. '_body' .. suffix, { spot.group }, {}, at },
      { d.mesh .. '_screen' .. suffix, { spot.group }, {}, { pos = xyz(centre) } },
    },
    controller = {
      { 'fileName' },
      { 'cargoEarthPhone', { webViewTag = '@cargo_earth_phone', cols = d.cols, rows = d.rows,
        width = d.px, height = d.py, fps = 15, shape = shape } },
    },
    triggers2 = triggers,
    triggerEventLinks2 = links,
  }
end

------------------------------------------------------------------------------------------ settings

-- { on = bool, where = 'middle' | 'wheel', spots = { [key] = spot }, nudge = { [key] = { x, y, z } } }
-- key: the model for the middle of the dash, 'wheel:<model>' behind the wheel
local cfg = { on = false, where = 'middle', shape = 'tall', spots = {}, nudge = {}, fix = {} }
M.store = {
  read = function() return jsonReadFile and jsonReadFile(M.FILE) or nil end,
  write = function(t) if jsonWriteFile then jsonWriteFile(M.FILE, t, true) end end,
}

function M.load()
  local ok, t = pcall(M.store.read)
  t = ok and type(t) == 'table' and t or {}
  cfg = { on = t.on == true, where = whereOf(t.where), shape = M.SHAPES[t.shape] and t.shape or 'tall', spots = {}, nudge = {}, fix = {} }
  for model, s in pairs(type(t.spots) == 'table' and t.spots or {}) do
    if type(s) == 'table' and s.v == M.SPOT_VERSION and pos(s.eye) and pos(s.centre) and type(s.group) == 'string' then
      local ok2 = true
      for _, k in ipairs({ 'ref', 'x', 'y' }) do
        if type(s[k]) ~= 'table' or type(s[k].name) ~= 'string' or not pos(s[k].pos) then ok2 = false end
      end
      if ok2 then
        cfg.spots[model] = { v = s.v, where = whereOf(s.where), eye = pos(s.eye), centre = pos(s.centre), group = s.group,
          ref = { name = s.ref.name, pos = pos(s.ref.pos) }, x = { name = s.x.name, pos = pos(s.x.pos) },
          y = { name = s.y.name, pos = pos(s.y.pos) } }
      end
    end
  end
  for model, n in pairs(type(t.nudge) == 'table' and t.nudge or {}) do cfg.nudge[model] = clampNudge(n) end
  for model, f in pairs(type(t.fix) == 'table' and t.fix or {}) do
    local c = M.cleanFix(f)
    if len(c) > 0 then cfg.fix[model] = { x = round(c.x), y = round(c.y), z = round(c.z) } end
  end
end

local function save() pcall(M.store.write, cfg) end

function M.isOn() return cfg.on end
cfg_on = M.isOn
cfgShape = M.shape
function M.setOn(on) cfg.on = on and true or false save() end
function M.where() return cfg.where end
-- the phone's shape for every car: 'tall' or 'land'. Returns true when it changed (the cars are built again; the spot
-- and the nudges stay, the phone's middle stays where it was)
function M.shape() return cfg.shape end
function M.setShape(sh)
  if not M.SHAPES[sh] or sh == cfg.shape then return false end
  cfg.shape = sh
  save()
  return true
end
-- the key a model's spot and nudges are kept under, for a place (default: where the phone stands now): the model for
-- the middle, 'wheel:<model>' behind the wheel. Each place keeps its own, so a failed move leaves the other as it was.
local function nkey(model, where)
  return model and ((where or cfg.where) == 'wheel' and 'wheel:' .. model or model) or nil
end
-- moves the phone to the middle of the dash or behind the wheel, in every car; each car is measured again for it.
-- Nudges are kept for each place apart. Returns true when it changed.
function M.setWhere(w)
  if not M.WHERE[w] or w == cfg.where then return false end
  cfg.where = w
  save()
  return true
end

-- the measured spot of this model, for where the phone stands now (each place has its own)
function M.spot(model)
  local s = model and cfg.spots[nkey(model)]
  return s and whereOf(s.where) == cfg.where and s or nil
end
function M.setSpot(model, spot)
  if model and type(spot) == 'table' then
    local k = nkey(model, whereOf(spot.where))
    cfg.spots[k] = spot
    cfg.fix[k] = nil -- measured again: the boxes are checked again too
    save()
  end
end
-- the click boxes' shift for this model where the phone stands now (see buildPart)
function M.fixOf(model) return M.cleanFix(model and cfg.fix[nkey(model)]) end
function M.setFix(model, f)
  if not model then return false end
  local c = M.cleanFix(f)
  cfg.fix[nkey(model)] = len(c) > 0 and { x = round(c.x), y = round(c.y), z = round(c.z) } or nil
  save()
  return true
end
function M.nudgeOf(model) return clampNudge(model and cfg.nudge[nkey(model)]) end

-- moves the phone of this model by one step along axis ('x' = left, 'y' = back toward the driver, 'z' = up), or puts
-- it back where it was measured (axis 'reset'). Returns true when it moved.
function M.nudge(model, axis, dir)
  if not model then return false end
  if axis == 'reset' then
    local had = cfg.nudge[nkey(model)] ~= nil
    cfg.nudge[nkey(model)] = nil
    save()
    return had
  end
  if axis ~= 'x' and axis ~= 'y' and axis ~= 'z' then return false end
  local n = M.nudgeOf(model)
  local before = n[axis]
  n[axis] = math.max(-M.NUDGE_MAX, math.min(M.NUDGE_MAX, round(before + (tonumber(dir) or 0) * M.NUDGE_STEP, 3)))
  if n[axis] == before then return false end
  cfg.nudge[nkey(model)] = n
  save()
  return true
end

-- the part for a car of this model, or nil when the switch is off or the car is not measured yet
function M.partFor(model)
  local spot = cfg.on and M.spot(model)
  return spot and M.buildPart(spot, cfg.nudge[nkey(model)], cfg.fix[nkey(model)], cfg.shape) or nil
end

------------------------------------------------------------------------------------------ the parts tree

-- true when a car's parts tree (config.partsTree) chooses the phone
function M.treeHasPhone(tree)
  local c = type(tree) == 'table' and type(tree.children) == 'table' and tree.children[M.SLOT]
  return type(c) == 'table' and c.chosenPartName == M.PART
end

-- puts the phone into (on) or takes it out of a parts tree; the slot entry is the shape the game's slot system writes
function M.setTreePhone(tree, on)
  if type(tree) ~= 'table' then return false end
  tree.children = type(tree.children) == 'table' and tree.children or {}
  if on then
    tree.children[M.SLOT] = { id = M.SLOT, path = '/' .. M.SLOT .. '/', chosenPartName = M.PART,
      partPath = '/' .. M.SLOT .. '/' .. M.PART }
  else
    tree.children[M.SLOT] = nil
  end
  return true
end

------------------------------------------------------------------------------------------ the jbeam lookup

local function modelOf(ioCtx)
  local dirs = type(ioCtx) == 'table' and ioCtx.preloadedDirs
  local first = type(dirs) == 'table' and dirs[1]
  return type(first) == 'string' and first:match('/vehicles/([^/]+)/') or nil
end
M.modelOf = modelOf

local SLOT_DEF = function()
  return { name = M.SLOT, allowTypes = { M.SLOT }, denyTypes = {}, default = '', description = 'Cargo Earth phone' }
end

local wrapped -- { io = module, getPart = original, ... }
local lookupWhy = {} -- model -> what the last lookup of the phone part found (for the log)
-- what the game's last lookup of the phone part found for this model, for the log
function M.lookupWhy(model)
  if not wrapped then return 'lookup not hooked' end
  return 'lookup ' .. tostring(lookupWhy[model] or lookupWhy['?'] or 'not asked')
end

-- Wraps the game's jbeam part lookup (lua/common/jbeam/io.lua). The slot system and the parts menu call it through the
-- module (jbeamIO.getPart(...)), so they see the slot and the part; nothing else changes. Safe to call again.
function M.install(io)
  if type(io) ~= 'table' or type(io.getPart) ~= 'function' then return false end
  if wrapped and wrapped.io == io then return true end
  if wrapped then M.uninstall() end
  local orig = {
    getPart = io.getPart,
    getAvailableParts = io.getAvailableParts,
    getAvailableSlotNameMap = io.getAvailableSlotNameMap,
    getCompatiblePartNamesForSlot = io.getCompatiblePartNamesForSlot,
  }
  local w = { io = io, orig = orig, enabled = true, hooks = {} }
  local function active(ioCtx)
    local model = modelOf(ioCtx)
    return w.enabled and ready and model and cfg.on and M.spot(model) and model or nil
  end
  w.getPartWrapper = function(ioCtx, partName, ...)
    if not w.enabled then return orig.getPart(ioCtx, partName, ...) end
    if partName == M.PART then
      local model = active(ioCtx)
      local ok, part = pcall(M.partFor, model)
      if ok and part then lookupWhy[modelOf(ioCtx) or '?'] = 'built' return part, '/vehicles/common/cargo_earth_phone/' .. M.PART .. '.jbeam' end
      -- why the part was not there, for the log when the car comes back without it
      local m = modelOf(ioCtx)
      local why = not ok and ('error: ' .. tostring(part)) or not m and ('no model in ' .. tostring(type(ioCtx) == 'table'
        and type(ioCtx.preloadedDirs) == 'table' and ioCtx.preloadedDirs[1])) or not ready and 'not ready'
        or not cfg.on and 'switched off' or 'not measured'
      lookupWhy[m or '?'] = why
      if log then log('W', 'cargoEarth', 'dash phone: part not built for ' .. tostring(m) .. ': ' .. why) end
      return nil
    end
    local part, file = orig.getPart(ioCtx, partName, ...)
    if type(part) == 'table' and part.slotType == 'main' and active(ioCtx) then
      -- a fresh copy every call, so adding to it is safe
      part.slots2 = type(part.slots2) == 'table' and part.slots2 or {}
      local has = false
      for _, s in ipairs(part.slots2) do if type(s) == 'table' and s.name == M.SLOT then has = true end end
      if not has then part.slots2[#part.slots2 + 1] = SLOT_DEF() end
    end
    return part, file
  end
  io.getPart = w.getPartWrapper
  if orig.getCompatiblePartNamesForSlot then
    io.getCompatiblePartNamesForSlot = function(ioCtx, slotDef, ...)
      if w.enabled and type(slotDef) == 'table' and slotDef.name == M.SLOT then
        if active(ioCtx) then return { M.PART }, {} end
        return {}, {}
      end
      return orig.getCompatiblePartNamesForSlot(ioCtx, slotDef, ...)
    end
  end
  if orig.getAvailableParts then
    io.getAvailableParts = function(ioCtx, ...)
      local res = orig.getAvailableParts(ioCtx, ...)
      if type(res) == 'table' and active(ioCtx) then
        res[M.PART] = { description = 'Cargo Earth phone', authors = 'Cargo Earth', slotInfoUi = {} }
      end
      return res
    end
  end
  if orig.getAvailableSlotNameMap then
    io.getAvailableSlotNameMap = function(ioCtx, ...)
      local res = orig.getAvailableSlotNameMap(ioCtx, ...)
      if type(res) == 'table' and active(ioCtx) then res[M.SLOT] = { M.PART } end
      return res
    end
  end
  for name in pairs(orig) do w.hooks[name] = io[name] end
  wrapped = w
  return true
end

-- Restore only hooks we still own. A later add-on may retain our wrapper, which becomes a passive delegate.
function M.uninstall()
  if not wrapped then return end
  wrapped.enabled = false
  for k, ours in pairs(wrapped.hooks) do
    if wrapped.io[k] == ours then wrapped.io[k] = wrapped.orig[k] end
  end
  wrapped = nil
end

------------------------------------------------------------------------------------------ cars with a running phone

local partCars = {} -- cars whose phone controller has started: their phone is on the dash
function M.partCar(id) if id then partCars[id] = true end end
-- the car is being respawned (maybe without the part) or removed: its new controller registers again if the part is there
function M.dropCar(id) if id then partCars[id] = nil end end
function M.isPartCar(id) return partCars[id] == true end
function M.partCarIds()
  local out = {}
  for id in pairs(partCars) do out[#out + 1] = id end
  table.sort(out)
  return out
end

-- for the phone's Settings. v: the player's car as gamecar describes it (model, id, config) or nil.
function M.state(v)
  local out = { on = cfg.on, where = cfg.where, shape = cfg.shape, car = v ~= nil and v.model ~= nil, ready = ready }
  if not out.car then return out end
  out.model = v.model
  out.placed = M.spot(v.model) ~= nil
  out.fitted = M.treeHasPhone(type(v.config) == 'table' and v.config.partsTree or v.tree)
  out.running = M.isPartCar(v.id)
  local n = M.nudgeOf(v.model)
  out.nudged = n.x ~= 0 or n.y ~= 0 or n.z ~= 0
  out.nudge = { x = math.floor(n.x * 100 + 0.5), y = math.floor(n.y * 100 + 0.5), z = math.floor(n.z * 100 + 0.5) }
  return out
end

-- the level is going away and its cars with it
function M.forget() partCars = {} end

-- the mod is unloading, or an old version left its floating picture in the scene: take it away
function M.remove()
  local r = scenetree and scenetree[M.OLD_RENDERER]
  if r then pcall(function() r:delete() end) end
end

return M

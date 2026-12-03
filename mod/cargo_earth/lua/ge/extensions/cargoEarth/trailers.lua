-- cargoEarth/trailers: the job's trailer as a real BeamNG vehicle. It is spawned behind the player's truck at the
-- pickup (no lat/lon to game coordinate conversion needed: the player is standing at the gate), the player backs up
-- and couples it, and at the delivery the trailer has to be near the truck.
--
-- Model names are BeamNG's stock trailers; override them in /settings/cargoEarth/config.json:
--   { "trailerModels": { "tanker": { "model": "tanker", "config": "" } } }
local M = {}

-- cargo trailer kind -> stock BeamNG model (not verified for every kind yet: check in game, see README "To check")
M.models = {
  curtain   = { model = 'dryvan' },
  -- cartrailer and a tow job's flatbed: see M.TOW_MODELS
  box       = { model = 'dryvan' },
  reefer    = { model = 'dryvan' },
  flatbed   = { model = 'flatbed' },
  lowloader = { model = 'flatbed' },
  log       = { model = 'flatbed' },
  container = { model = 'flatbed' },
  tipper    = { model = 'frameless_dump' },
  silo      = { model = 'tanker' },
  tanker    = { model = 'tanker' },
  livestock = { model = 'dryvan' },
}
M.BEHIND_M = 16      -- spawn distance behind the truck's centre
M.NEAR_M = 30        -- a trailer this close to the truck counts as with it

local id = nil       -- the job trailer's vehicle id
local towed = {}     -- vehicle ids of the cars on a tow job's trailer
local loaded = {}    -- [vehicle id] = true for the towed cars that were put on the deck (Load, or spawned there)
-- Jan: the broken-down cars are spawned (and crumpled) out of sight when the job starts, then put by the road before
-- the player gets there: no spawn lag and no crumple at the pickup.
local deckPose = {}  -- last stable position and orientation of each loaded car in trailer coordinates
local lastTrailerPos, teleportFinished, worldWasMoving
local restorePose = {}  -- placement retries retain the original pose
local staged = {}    -- [vehicle id] = seconds until it is hidden (setActive 0), or 0 once hidden
local placedOut = false   -- the staged cars stand by the road at the pickup
-- Jan's review 2026-11-30: BeamNG.Earth may import a building or road mesh around a car just put down. Spots must hold
-- the same ground for a moment first (groundSeen), and each car is watched for a few seconds after (placedWatch): one
-- that jumped is put back.
local groundSeen = nil    -- { key, zs = { ground z per spot }, t = clock when first seen }
local placedWatch = {}    -- [vehicle id] = { pos, dir, left = seconds, tries }
-- Straps (cargoEarth/straps): [vehicle id] = true for a strapped car. A car not in it rides loose.
local strapped = {}
local settling = {}           -- [vehicle id] = simulation seconds left to settle after loading (strapped or loose)
local strapping = false       -- Jan, 2026-11-30: straps are an experimental choice when loading (M.setStrapping)
local strapsBroke = false     -- read once by core (M.strapsBroke)
local strapMeter = nil        -- the trailer's change of speed (created on first use)
local excuseLeft = 0          -- seconds new damage on the towed cars is not the driver's (M.towExcusedDamage)
local excusedDamage, lastDamage = 0, nil

-- Tow trailers: the first stock model found is used (override with trailerModels.cartrailer / .flatbed).
-- Each is a model, or { model, configuration }. BeamNG 0.40 has no 'cartrailer': the 22 ft tilt deck is its car
-- trailer, the small TSFB flatbed the fallback (its configuration given: spawned without one it failed to load).
-- The small car trailer (Jan: the 22 ft one is too big and heavy for a small car) is the Large Box Utility Trailer
-- (Jan's pick: 490 kg, floor 4.2 m x 1.9 m inside its low sides) with its tailgate left off, so a car a little longer
-- than the floor can stand on it; the smaller TSFB (3.5 m deck, ramp door off) when the game lacks it.
M.SMALL_CONFIG = { format = 2, model = 'boxutility_large', parts = { boxutility_large_load = '', boxutility_tailgate = '' } }
M.SMALL_FALLBACK = { format = 2, model = 'tsfb', parts = { tsfb_load = '', tsfb_ramp = '' } }
M.TOW_MODELS = { cartrailer = { { 'tiltdeck', '22ft_standard' }, { 'tsfb', 'unloaded' }, 'cartrailer' },
  smalltrailer = { { 'boxutility_large', M.SMALL_CONFIG }, { 'tsfb', M.SMALL_FALLBACK } }, flatbed = { 'flatbed' } }
M.DECK_LIFT = 0.15   -- metres above the deck a towed car's lowest point is let down from
-- the deck of each tow trailer model: its height above the ground under the trailer, and how far its middle is behind
-- the middle of the trailer's box (the drawbar makes the box longer at the front). From the models' jbeam nodes.
M.DECK = { tiltdeck = { h = 0.9, back = 0.9 }, tsfb = { h = 0.75, back = 0.6 }, boxutility_large = { h = 0.63, back = 0.35 },
  flatbed = { h = 1.45, back = 0 } }
M.DECK_DEFAULT = { h = 0.9, back = 0.4 }
M.HITCH_TRIES = 120  -- frames to wait for the game to know a new trailer's couplers
local kindOut = nil  -- the tow trailer kind that is out (for its deck)
local adopted = false  -- the model of the player's own trailer when that is the one out (coupled before the job): never deleted
local hitchWanted = nil  -- { vehicle id, trailer id, frames left }: couple the trailer that was just spawned
local pool = {}     -- [pool trailer id] = vehicle id: your own trailers that are out (cargoEarth/trailerpool, rigs)

function M.configure(cfg)
  for k, v in pairs((cfg and cfg.trailerModels) or {}) do
    if type(v) == 'table' and type(v.model) == 'string' then M.models[k] = v end
  end
end

local function obj()
  if not id then return nil end
  local o = scenetree.findObjectById(id)
  if not o then id, adopted = nil, false end
  return o
end

function M.exists() return obj() ~= nil end

function M.id() return obj() and id or nil end

M.AGGREGATE_SLOTS = { 'FA', 'FB', 'FC', 'FD', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'RA', 'RB', 'RC', 'RD' }
M.AGGREGATE_L = 800 * #M.AGGREGATE_SLOTS

local function freightConfig(kind)
  if kind == 'fluid' then
    return 'tanker', 'vehicles/tanker/career_shuffleboard_empty_long.pc'
  end
  local config = jsonReadFile('vehicles/dryvan/48ft.pc')
  if type(config) ~= 'table' or type(config.parts) ~= 'table' then return end
  local parts = config.parts
  parts.dryvan_load_F = 'dryvan_load_F_cargo_load_box_4XL'
  parts.dryvan_load_M = 'dryvan_load_M_cargo_load_box_8xl'
  parts.dryvan_load_R = 'dryvan_load_R_cargo_load_box_4XL'
  if kind == 'dryBulk' then
    -- every box slot of the trailer takes the game's 800 L aggregate box in place of the parcel box (same slot type,
    -- checked in common.zip vehicles/common/cargo/loads_XL): 16 boxes, 12,800 L
    for _, suffix in ipairs(M.AGGREGATE_SLOTS) do
      parts['cargo_load_box_XL_' .. suffix .. '_90deg'] = 'cargo_load_aggregate_box_XL_' .. suffix .. '_90deg'
    end
  end
  return 'dryvan', config
end

-- Where a trailer can stand at p, or nil: on a surface near the truck's height (a ray from a little above the truck,
-- never from high up, where it stopped on a roof or a bridge over the yard), with headroom over it (not under a
-- balcony, an overhang or a low bridge). refZ: the truck's height.
M.SPAWN_SLOPE_M = 3.5   -- the ground behind may be this much higher or lower than the truck (a ramp, a hill)
M.HEADROOM_M = 4       -- a box trailer is about 4 m tall
local function trailerGround(p, refZ)
  local top = refZ + 2.5
  local d = castRayStatic(vec3(p.x, p.y, top), vec3(0, 0, -1), 10)
  if not d or d >= 10 then return nil, 'no ground behind you' end
  local z = top - d
  if math.abs(z - refZ) > M.SPAWN_SLOPE_M then return nil, 'no level ground behind you' end
  -- a low roof (a carport, a shelter) under the start of the ray: ground below it nearer the truck's height
  local under = castRayStatic(vec3(p.x, p.y, z - 0.3), vec3(0, 0, -1), 6)
  if under and under < 6 and math.abs(z - 0.3 - under - refZ) < math.abs(z - refZ) then
    return nil, 'a roof or a bridge is over the spot behind you'
  end
  local up = castRayStatic(vec3(p.x, p.y, z + 0.3), vec3(0, 0, 1), M.HEADROOM_M)
  if up and up < M.HEADROOM_M then return nil, 'a roof or a bridge is over the spot behind you' end
  return z
end
M.trailerGround = trailerGround

-- A direction flattened to the ground and of length 1 (north when it has none).
function M.flatDir(d)
  local v = vec3(d.x, d.y, 0)
  return v:length() > 1e-3 and v:normalized() or vec3(0, 1, 0)
end

-- A trailer of this model (and configuration: a .pc path or a table) spawned on the ground behind the player's vehicle
-- (or at `at` = { pos, dir }: where the trailer it replaces stood). The vehicle, or nil and why.
local function spawnBehind(veh, model, config, at)
  local pos, dir = veh:getPosition(), veh:getDirectionVector()
  if at then pos, dir = at.pos, vec3(at.dir) end
  dir.z = 0
  if dir:length() < 1e-3 then return nil, 'vehicle has no direction' end
  dir = dir:normalized()
  local p = at and vec3(pos.x, pos.y, pos.z) or pos - dir * M.BEHIND_M
  local z, why = trailerGround(p, pos.z)
  if not z then return nil, why, true end
  p.z = z + 0.3
  local opt = { pos = p, rot = quatFromDir(dir, vec3(0, 0, 1)), autoEnterVehicle = false }
  if config and config ~= '' then opt.config = config end
  local ok, v = pcall(core_vehicles.spawnNewVehicle, model, opt)
  if not ok or not v then return nil, 'could not spawn ' .. tostring(model) .. ': ' .. tostring(v) end
  -- spawning can switch the camera to the new vehicle: give it back
  if be and be.enterVehicle then pcall(be.enterVehicle, be, 0, veh) end
  return v
end

-- Spawn the trailer for this kind behind the player's vehicle. True, or false and why.
function M.spawn(kind, freightKind)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not veh then return false, 'no player vehicle' end
  local m = M.models[kind] or M.models.curtain
  if freightKind then
    local model, config = freightConfig(freightKind)
    if not model then return false, 'The stock freight trailer configuration is unavailable.' end
    m = { model = model, config = config }
  end
  -- room for it first (Jan's review, 2026-11-30: a company trailer landed wherever 16 m behind was)
  local room, whyNot = M.roomBehind(kind, freightKind and M.FREIGHT_LEN or nil)
  if not room then return false, M.noRoom(whyNot) end
  M.remove()
  local v, why, noRoom = spawnBehind(veh, m.model, m.config)
  if not v then return false, noRoom and M.noRoom(why) or why end
  id = v:getID()
  return true
end

M.FREIGHT_LEN = 16   -- metres a company semi trailer takes behind the tractor
-- The player's message when a trailer has no place behind them.
function M.noRoom(why)
  return 'No room for the trailer (' .. tostring(why) .. '). Pull forward onto open, level ground and stop again.'
end

function M.coupledIds(vehicleId, trailerId)
  local couplings = core_vehicles and core_vehicles.vehsCouplings
  local attached = couplings and couplings[vehicleId]
  return trailerId ~= nil and attached ~= nil and attached[trailerId] == true
end

function M.coupled(vehicleId) return M.coupledIds(vehicleId, id) end

M.TELEPORT_M = 60   -- a trailer that moves this far in one frame was teleported
M.DECK_NEAR_M = 8    -- a loaded car this close to the trailer still counts as on its deck
M.TRAILER_LEN = { cartrailer = 9.5, smalltrailer = 6, flatbed = 15 }   -- metres behind the vehicle a trailer of this kind takes

-- Other vehicles (parked cars, traffic) standing in a box: centre c, unit direction dir, half length and half width
-- (each vehicle by its own bounding box when the game gives one). The first one found, or nil.
local function vehicleIn(c, dir, halfLen, halfWid, skip)
  local right = vec3(dir.y, -dir.x, 0)
  local list = getAllVehicles and getAllVehicles() or {}
  for _, o in ipairs(list) do
    local vid = o:getID()
    if not skip[vid] then
      local p = o:getPosition()
      local r = 1.2
      pcall(function() local e = o:getSpawnWorldOOBB():getHalfExtents() r = math.min(3, math.max(e.x, e.y)) end)
      local d = p - c
      local along, side = math.abs(d:dot(dir)), math.abs(d:dot(right))
      if along <= halfLen + r * 0.8 and side <= halfWid + r * 0.6 and math.abs(d.z) < 4 then return o end
    end
  end
end

-- Is there room behind the player's vehicle for this kind of trailer (no other vehicle, wall or building there)?
-- True, or false and why.
function M.roomBehind(kind, lenM)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not veh then return false, 'no player vehicle' end
  local dir = veh:getDirectionVector()
  dir.z = 0
  if dir:length() < 1e-3 then return true end
  dir = dir:normalized()
  local half = 2.4
  pcall(function() half = veh:getSpawnWorldOOBB():getHalfExtents().y end)
  local len = lenM or M.TRAILER_LEN[kind] or 14
  local pos = veh:getPosition()
  local c = pos - dir * (half + len / 2 + 0.3)
  local skip = { [veh:getID()] = true }
  if id then skip[id] = true end
  for _, vid in pairs(pool) do skip[vid] = true end
  for _, tid in ipairs(towed) do skip[tid] = true end
  if vehicleIn(c, dir, len / 2, 1.3, skip) then return false, 'another car stands behind you' end
  -- measured from under the vehicle itself: the ground there is known (a truck facing downhill has higher ground
  -- behind it than its own height), and the rays only see static things, not the vehicle
  if M.wallAlong(pos, -dir, half + len, pos.z) then return false, 'a wall or a building is behind you' end
  return true
end

-- Is there a wall or a building within len metres from `from` along the flat direction dir? The ground is sampled
-- every WALL_STEP_M and looked along 1.2 m above it, so a truck parked facing downhill does not take the rising road
-- behind it for a wall. Ground that rises faster than a road can (WALL_GRADE, at least WALL_RISE_M) is the top of something
-- standing there, not ground (Codex: a low building at the far end lifted the ray over it). refZ: the vehicle's height.
M.WALL_STEP_M = 2
M.WALL_GRADE = 0.35        -- ground rising faster than this (35 %) between two samples is something standing there
M.WALL_RISE_M = 0.35       -- ... and at least this much (a curb is not a wall)
M.WALL_RAYS = { 1.2, 0.5 } -- looked along at these heights above the ground: a low barrier between two samples too
function M.wallAlong(from, dir, len, refZ)
  if not (len and len > 0.1) then return false end
  -- each sample looks down from no higher than the ray it follows, so a roof or a bridge over the spot is never taken
  -- for the ground (Codex: under a carport every sample landed on its roof and the rays ran over the walls)
  local function ground(p, top)
    local down = castRayStatic(vec3(p.x, p.y, top), vec3(0, 0, -1), 12)
    return (down and down < 12) and (top - down) or nil
  end
  local prevG = ground(from, refZ + 0.5) or refZ
  local prevP = from
  local steps = math.max(1, math.ceil(len / M.WALL_STEP_M))
  local run = len / steps
  for i = 1, steps do
    local p = from + dir * (len * i / steps)
    local g = ground(p, prevG + 1.2)
    if not g then return true end   -- nothing under the ray's height there: inside a slope or a block, or a drop
    if g - prevG > math.max(M.WALL_RISE_M, M.WALL_GRADE * run) then return true end
    for _, h in ipairs(M.WALL_RAYS) do
      local a, b = vec3(prevP.x, prevP.y, prevG + h), vec3(p.x, p.y, g + h)
      local d = b - a
      local dist = d:length()
      if dist > 0.01 then
        local hit = castRayStatic(a, d * (1 / dist), dist + 0.1)
        if hit ~= nil and hit < dist then return true end
      end
    end
    prevG, prevP = g, p
  end
  return false
end

-- Is there room where the player's car stands for a vehicle lenM long to replace it (a company bus, coach or truck)?
-- Checked lenM * SWAP_SHARE ahead and behind: the game puts the new vehicle where the old one is, and where its length
-- goes from there depends on the model. True, or false and why.
M.SWAP_SHARE = 0.6
function M.roomForSwap(lenM)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not veh then return true end
  local dir = veh:getDirectionVector()
  dir.z = 0
  if dir:length() < 1e-3 then return true end
  dir = dir:normalized()
  local reach = (lenM or 8) * M.SWAP_SHARE
  local pos = veh:getPosition()
  -- your own vehicles do not count: the job trailer, your trailers and whatever is coupled to the car
  local skip = { [veh:getID()] = true }
  if id then skip[id] = true end
  for _, vid in pairs(pool) do skip[vid] = true end
  for _, tid in ipairs(towed) do skip[tid] = true end
  local couplings = core_vehicles and core_vehicles.vehsCouplings
  for vid in pairs(couplings and couplings[veh:getID()] or {}) do skip[vid] = true end
  -- half a vehicle's width to each side (a car parked in the next bay is not in the way)
  if vehicleIn(pos, dir, reach, 1.0, skip) then return false, 'another vehicle is too close' end
  for _, way in ipairs({ dir, dir * -1 }) do
    if M.wallAlong(pos, way, reach, pos.z) then return false, 'a wall or a building is too close' end
  end
  return true
end

-- Metres between the trailer and the player's vehicle, or nil.
function M.distanceToPlayer()
  local o = obj()
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not o or not veh then return nil end
  return (o:getPosition() - veh:getPosition()):length()
end

function M.withPlayer()
  local d = M.distanceToPlayer()
  return d ~= nil and d <= M.NEAR_M
end

local function removeTowed()
  for _, tid in ipairs(towed) do
    local o = scenetree.findObjectById(tid)
    if o then o:delete() end
  end
  deckPose, restorePose, lastTrailerPos, teleportFinished, worldWasMoving = {}, {}, nil, false, false
  towed, loaded, staged, placedOut = {}, {}, {}, false
  groundSeen, placedWatch = nil, {}
  strapped, settling, strapsBroke, excuseLeft, excusedDamage, lastDamage = {}, {}, false, 0, 0, nil
  -- strapping stays: the load paths clear the deck first and then spawn the cars (core sets it before each)
  if strapMeter then strapMeter.reset() end
end

function M.adopted() return obj() ~= nil and adopted ~= false end

function M.remove()
  removeTowed()
  hitchWanted, kindOut = nil, nil
  local o = obj()
  if o and not adopted then o:delete() end
  id, adopted = nil, false
end

-- A tow job ends: its cars go, and its trailer when it is a tow trailer (a freight trailer that is out stays).
function M.removeTow()
  removeTowed()
  if kindOut then M.remove() end
end

-- Is this stock model in the game?
function M.modelExists(model)
  if type(model) ~= 'string' or not core_vehicles or not core_vehicles.getModel then return false end
  local ok, info = pcall(core_vehicles.getModel, model)
  return ok and type(info) == 'table' and info.model ~= nil
end

-- The models from `list` that exist in the game.
function M.existing(list)
  local out = {}
  for _, m in ipairs(list or {}) do if M.modelExists(m) then out[#out + 1] = m end end
  return out
end

-- The stock model for a tow trailer kind, or nil when the game has none.
function M.towModel(kind)
  local custom = M.models[kind]
  if custom and custom.model and M.modelExists(custom.model) then return custom.model, custom.config end
  for _, m in ipairs(M.TOW_MODELS[kind] or {}) do
    local model, config = m, nil
    if type(m) == 'table' then model, config = m[1], m[2] end
    if M.modelExists(model) then return model, config end
  end
end

-- Parked, engine off, hazard lights on (vehicle-side Lua, each call guarded).
-- parking brake (rear wheels in most cars) and the foot brake held (all four: Jan, 2026-11-30), engine off
local PARK_CMD = 'if input and input.event then input.event("parkingbrake", 1, 2) input.event("brake", 1, 2) end '
  .. 'if electrics and electrics.setIgnitionLevel then electrics.setIgnitionLevel(0) end '
  .. 'if electrics and electrics.set_warn_signal then pcall(electrics.set_warn_signal, true) end'

-- wreck: { kind, seed } for the vehicle-side cargoEarth_wreck, or nil for an undamaged car
-- air: spawned in the air out of sight (no ground under it: the wreck pushes back on a rolled roof too)
local function wreckCmd(wreck, onDeck, air)
  if type(wreck) ~= 'table' or type(wreck[1]) ~= 'string' then return '' end
  return string.format(' extensions.load("cargoEarth_wreck") if extensions.cargoEarth_wreck then '
    .. 'extensions.cargoEarth_wreck.start(%q, %d, %s, %s) end', wreck[1], math.floor(tonumber(wreck[2]) or 1),
    onDeck and 'true' or 'false', air and 'true' or 'false')
end

-- How far a car's position is above its lowest point (its box bottom), so its wheels, not its middle, go on the deck.
local function lowestBelow(o)
  local ok, lift = pcall(function()
    local box = o:getSpawnWorldOOBB()
    return o:getPosition().z - (box:getCenter().z - box:getHalfExtents().z)
  end)
  return ok and type(lift) == 'number' and math.max(0, math.min(lift, 2)) or 0.5
end

-- Where the middle of a car's body is from its position (its ref node), in its own frame: metres forward and to the
-- right. The game moves a car by its ref node, which is not the middle of the body (Jan: 3 of 3 cars sat left of the
-- deck's middle). From the nodes of its main body only (the cluster of its ref node, as the game's spawn.lua does),
-- so parts broken off and lying about do not count. 0, 0 when the game cannot tell.
local function bodyOffset(o)
  local ok, f, r = pcall(function()
    local fwd = vec3(o:getDirectionVector())
    fwd.z = 0
    fwd = fwd:normalized()
    local right = vec3(fwd.y, -fwd.x, 0)
    local clusters = o:getNodeClusters()
    local main = clusters and clusters[o:getRefNodeId() + 1]
    local f0, f1, r0, r1
    for i = 0, o:getNodeCount() - 1 do
      if not main or clusters[i + 1] == main then
        local q = vec3(o:getNodePosition(i))
        local a, b = q:dot(fwd), q:dot(right)
        if not f0 then f0, f1, r0, r1 = a, a, b, b
        else f0, f1, r0, r1 = math.min(f0, a), math.max(f1, a), math.min(r0, b), math.max(r1, b) end
      end
    end
    if not f0 then return 0, 0 end
    return (f0 + f1) / 2, (r0 + r1) / 2
  end)
  if not ok or type(f) ~= 'number' or type(r) ~= 'number' or math.abs(f) > 4 or math.abs(r) > 2 then return 0, 0 end
  return f, r
end
M.bodyOffset = bodyOffset

-- The position for a car so the middle of its body is over p.x, p.y once it faces dir (flat, unit).
local function centred(o, p, dir)
  local f, r = bodyOffset(o)
  local right = vec3(dir.y, -dir.x, 0)
  return vec3(p.x - dir.x * f - right.x * r, p.y - dir.y * f - right.y * r, p.z)
end

local function trailerFrame(trailer)
  local forward = trailer:getDirectionVector():normalized()
  local right = forward:cross(trailer:getDirectionVectorUp()):normalized()
  return { pos = trailer:getPosition(), forward = forward, right = right, up = right:cross(forward) }
end

local function relative(frame, v)
  return vec3(v:dot(frame.right), v:dot(frame.forward), v:dot(frame.up))
end

local function worldVector(frame, v)
  return frame.right * v.x + frame.forward * v.y + frame.up * v.z
end

local function remember(frame, car)
  deckPose[car:getID()] = { pos = relative(frame, car:getPosition() - frame.pos),
    dir = relative(frame, car:getDirectionVector()), up = relative(frame, car:getDirectionVectorUp()) }
end

local function spawnCar(model, p, dir, wreck, onDeckSpot, air, slot)
  local ok, v = pcall(core_vehicles.spawnNewVehicle, model, { pos = p, rot = quatFromDir(dir, vec3(0, 0, 1)),
    autoEnterVehicle = false })
  if not ok or not v then return false end
  -- spawned on a deck: its body's middle over the spot, lifted so its lowest point, not its middle, is at the spot
  if onDeckSpot then
    local lift = lowestBelow(v)
    local c = centred(v, p, dir)
    pcall(function() v:setPosition(vec3(c.x, c.y, p.z + lift)) end)
  end
  towed[slot or (#towed + 1)] = v:getID()
  if onDeckSpot then
    loaded[v:getID()] = true
    M.strap(v:getID())
    local frame = trailerFrame(obj())
    remember(frame, v)
    lastTrailerPos = frame.pos
  end
  v:queueLuaCommand(PARK_CMD .. wreckCmd(wreck, onDeckSpot, air))
  return true
end

-- Move a car without a reset, so it keeps its damage: the game's own way (spawn.lua setSafePositionRec: the car's
-- cluster moved and turned about its ref node, its speed zeroed). p: where its ref node goes; dir: it faces this way.
local function moveKeep(o, p, dir, up)
  return pcall(function()
    local ref = o:getRefNodeId()
    local cur = quatFromDir(vec3(o:getDirectionVector()), vec3(o:getDirectionVectorUp()))
    local diff = cur:inversed() * quatFromDir(dir, up or vec3(0, 0, 1))
    o:setClusterPosRelRot(ref, p.x, p.y, p.z, diff.x, diff.y, diff.z, diff.w)
    o:applyClusterVelocityScaleAdd(ref, 0, 0, 0, 0)
  end)
end

-- Move a car that is out, its body's middle over the spot, keeping its damage (moveKeep); when the game cannot, with
-- setPositionRotation, which resets the car (the wreck extension then damages it again); vehicles face backwards there,
-- so the rotation is turned around as the game's own callers do.
local function moveCar(o, p, dir)
  local c = centred(o, p, dir)
  local z = p.z + lowestBelow(o)
  if moveKeep(o, vec3(c.x, c.y, z), dir) then return true end
  local rot = quatFromDir(-dir, vec3(0, 0, 1))
  return pcall(function() o:setPositionRotation(c.x, c.y, z, rot.x, rot.y, rot.z, rot.w) end)
end

-- The first coupler node of a vehicle with this tag (as the game lists them in core_vehicles), checking `first`
-- (couplerTag or tag) before the other name.
local function couplerNode(vid, tag, first)
  local cache = core_vehicles and core_vehicles.vehsCouplerCache and core_vehicles.vehsCouplerCache[vid]
  if type(cache) ~= 'table' then return nil end
  local second = first == 'couplerTag' and 'tag' or 'couplerTag'
  for _, key in ipairs({ first, second }) do
    for cid, n in pairs(cache) do
      if type(n) == 'table' and n[key] == tag then return cid end
    end
  end
end

-- Put the trailer on the vehicle's hitch the way the game itself does after a reset (spawn.placeTrailer: moved to
-- the hitch, then the game's auto coupling latches it). True when done, false while the couplers are not known yet,
-- nil when the two have no hitch in common.
local latch = nil   -- { vehicle id, trailer id, tag, car node, trailer node, seconds left, next try }: after placing
local hitchFailed = false

local function hitchNow(vid, tid)
  if not (spawn and spawn.placeTrailer and core_vehicles and core_vehicles.couplerTagsOptions) then return nil end
  local offsets = core_vehicles.vehsCouplerOffset or {}
  if not offsets[vid] or not offsets[tid] then return false end
  for _, tag in ipairs({ 'tow_hitch', 'fifthwheel', 'gooseneck_hitch', 'pintle', 'fifthwheel_v2' }) do
    local vc, tc = couplerNode(vid, tag, 'couplerTag'), couplerNode(tid, tag, 'tag')
    if vc and tc and vc ~= nil and offsets[vid][vc] and offsets[tid][tc] then
      local ok, err = pcall(spawn.placeTrailer, vid, offsets[vid][vc], tid, offsets[tid][tc], tag)
      log('I', 'cargoEarth', string.format('trailer %s placed on the %s hitch of %s: %s', tostring(tid), tag, tostring(vid),
        ok and 'ok' or tostring(err)))
      -- the game's auto coupling should latch it; it is checked and helped along for a few seconds (M.update)
      if ok then latch = { vid, tid, tag, vc, tc, 6, 0.5 } end
      return ok
    end
  end
  log('W', 'cargoEarth', 'no hitch in common between vehicle ' .. tostring(vid) .. ' and trailer ' .. tostring(tid))
  return nil
end

-- World metres between two coupler nodes, or nil.
local function couplerGap(vid, vc, tid, tc)
  local ok, d = pcall(function()
    local a, b = scenetree.findObjectById(vid), scenetree.findObjectById(tid)
    local pa = a:getPosition() + a:getNodePosition(vc)
    local pb = b:getPosition() + b:getNodePosition(tc)
    return (pa - pb):length()
  end)
  return ok and type(d) == 'number' and d or nil
end

-- After placing: is it coupled? If not, ask the car to latch its coupler again (as the game's auto coupling does every
-- half second); give up after a few seconds and say so (M.hitchFailed), with the gap in the log.
local function latchTick(dt)
  local l = latch
  if not l then return end
  if not scenetree.findObjectById(l[1]) or not scenetree.findObjectById(l[2]) then latch = nil return end
  if M.coupledIds(l[1], l[2]) then
    log('I', 'cargoEarth', 'trailer coupled')
    latch = nil
    return
  end
  l[6], l[7] = l[6] - dt, l[7] - dt
  if l[7] <= 0 then
    l[7] = 0.5
    local car = scenetree.findObjectById(l[1])
    pcall(function() car:queueLuaCommand(string.format('beamstate.activateAutoCoupling(%q) beamstate.attachCouplers(%q)', l[3], l[3])) end)
  end
  if l[6] <= 0 then
    local gap = couplerGap(l[1], l[4], l[2], l[5])
    log('W', 'cargoEarth', string.format('trailer did not couple (%s, coupler gap %s m)', l[3], gap and string.format('%.2f', gap) or '?'))
    hitchFailed, latch = true, nil
  end
end

-- Did the last hitch fail to latch? (read once: true clears it)
function M.hitchFailed()
  local f = hitchFailed
  hitchFailed = false
  return f
end
function M.latching() return latch ~= nil end

function M.onTeleported()
  if next(deckPose) then teleportFinished = true end
end

function M.onRebased()
  lastTrailerPos = nil
  -- the world moved under every car: a watched car starts again from where it stands now (Codex), and ground seen
  -- before the move is looked at again
  groundSeen = nil
  for tid, w in pairs(placedWatch) do
    local o = scenetree.findObjectById(tid)
    if o then
      local p = o:getPosition()
      w.pos, w.left = vec3(p.x, p.y, p.z), M.WATCH_S
    else placedWatch[tid] = nil end
  end
end

-- Are the cars loaded next strapped down? Set before loadTowed, recoverTowed and spawnTow (the player's choice
-- when loading, kept on the job).
function M.setStrapping(on) strapping = on == true end

-- Tie a towed car down (cargoEarth/straps): it settles for a moment first, then its place on the deck is held.
-- Every loaded car settles (its damage then excused); it is held only when the player chose straps (M.setStrapping).
function M.strap(tid)
  settling[tid] = require('cargoEarth/straps').SETTLE_S
  excuseLeft = math.max(excuseLeft, settling[tid] + 1)
  strapped[tid] = strapping or nil
end

-- Did the straps break since the last ask? (read once: true clears it)
function M.strapsBroke()
  local b = strapsBroke
  strapsBroke = false
  return b
end

-- How many of the towed cars are strapped down.
function M.strappedCount()
  local n = 0
  for tid in pairs(strapped) do if loaded[tid] then n = n + 1 end end
  return n
end

-- The trailer's velocity along the ground, or nil.
local function velocityXY(o)
  local ok, x, y = pcall(function()
    if o.getVelocityXYZ then
      local vx, vy = o:getVelocityXYZ()
      return vx, vy
    end
    local v = o:getVelocity()
    return v.x, v.y
  end)
  if ok and type(x) == 'number' and type(y) == 'number' then return x, y end
end

-- Put a strapped car back in its place and give it the trailer's speed (moveKeep zeroes it).
local function pullBack(car, target, dir, up, vx, vy, vz)
  return pcall(function()
    local ref = car:getRefNodeId()
    local cur = quatFromDir(vec3(car:getDirectionVector()), vec3(car:getDirectionVectorUp()))
    local diff = cur:inversed() * quatFromDir(dir, up)
    car:setClusterPosRelRot(ref, target.x, target.y, target.z, diff.x, diff.y, diff.z, diff.w)
    car:applyClusterVelocityScaleAdd(ref, 0, vx or 0, vy or 0, vz or 0)
  end)
end

-- dt: real seconds of this frame (a long one is a hitch in the game); dtSim: simulation seconds.
local function followTick(dt, dtSim)
  if not next(loaded) then return end
  local straps = require('cargoEarth/straps')
  local earth = require('cargoEarth/earth')
  strapMeter = strapMeter or straps.meter()
  local lag = (dt or 0) > straps.LAG_S
  if lag then excuseLeft = math.max(excuseLeft, straps.EXCUSE_S) end
  if earth.towWorldMoving() then
    worldWasMoving = true
    strapMeter.reset()
    excuseLeft = math.max(excuseLeft, straps.EXCUSE_S)
    return
  end
  -- The finish hook may run later in the first ready frame.
  if worldWasMoving then
    worldWasMoving = false
    if not teleportFinished then return end
  end
  local trailer = obj()
  if not trailer then
    teleportFinished, restorePose = false, {}
    return
  end
  local frame = trailerFrame(trailer)
  local jumped = lastTrailerPos and (frame.pos - lastTrailerPos):length() > M.TELEPORT_M
  if teleportFinished or jumped then
    for tid, pose in pairs(deckPose) do restorePose[tid] = pose end
    strapMeter.reset()
    excuseLeft = math.max(excuseLeft, straps.EXCUSE_S)
  end
  teleportFinished, lastTrailerPos = false, frame.pos
  local vx, vy = velocityXY(trailer)
  local g = nil
  if lag or not vx or (dtSim or 0) <= 0 then strapMeter.reset()
  else g = strapMeter.add(dtSim, vx, vy) end
  local vz = 0
  pcall(function() local _, _, z = trailer:getVelocityXYZ() vz = tonumber(z) or 0 end)
  for tid in pairs(loaded) do
    local car = scenetree.findObjectById(tid)
    if not car then
      restorePose[tid], strapped[tid], settling[tid] = nil, nil, nil
    else
      local pose = restorePose[tid]
      local settle = settling[tid]
      if pose then
        local target = frame.pos + worldVector(frame, pose.pos)
        local aligned = (relative(frame, car:getDirectionVector()) - pose.dir):length() < 0.02
            and (relative(frame, car:getDirectionVectorUp()) - pose.up):length() < 0.02
        if ((car:getPosition() - target):length() < 0.15 and aligned) or
            moveKeep(car, target, worldVector(frame, pose.dir), worldVector(frame, pose.up)) then
          restorePose[tid] = nil
        end
      elseif strapped[tid] and (settle or 0) <= 0 and deckPose[tid] then
        -- strapped down: held in its place, unless a crash breaks the straps
        local p = deckPose[tid]
        local target = frame.pos + worldVector(frame, p.pos)
        local drift = (car:getPosition() - target):length()
        local turn = math.max((relative(frame, car:getDirectionVector()) - p.dir):length(),
          (relative(frame, car:getDirectionVectorUp()) - p.up):length())
        local what = straps.decide(drift, turn, g, lag)
        if what == 'snap' then
          strapped[tid], strapsBroke = nil, true
          log('I', 'cargoEarth', string.format('straps broke (shift %.2f m, %.1f g)', drift, g or 0))
        elseif what == 'pull' then
          pullBack(car, target, worldVector(frame, p.dir), worldVector(frame, p.up), vx, vy, vz)
          excuseLeft = math.max(excuseLeft, 0.3)
        end
      elseif (car:getPosition() - frame.pos):length() <= require('cargoEarth/tow').ON_BOARD_M then
        remember(frame, car)
        if settle then settling[tid] = math.max(0, settle - (dtSim or dt or 0)) end
      else
        deckPose[tid] = nil
      end
    end
  end
end

-- Damage on the towed cars that came while the driver could not help it (a hitch in the game, a teleport, the
-- settling after loading, a strap pulling a car back): core takes it off what the job pays for.
local function excuseTick(dt)
  if #towed == 0 then lastDamage = nil return end
  local d = M.towedDamage()
  -- settling runs on simulation time (slow motion stretches it): excused for as long as any car settles
  local settle = false
  for tid, left in pairs(settling) do if loaded[tid] and left > 0 then settle = true break end end
  if lastDamage and (excuseLeft > 0 or settle) and d > lastDamage then excusedDamage = excusedDamage + (d - lastDamage) end
  lastDamage = d
  excuseLeft = math.max(0, excuseLeft - (dt or 0))
end

function M.towExcusedDamage() return excusedDamage end

function M.restoringTow()
  return teleportFinished or next(restorePose) ~= nil or (next(loaded) ~= nil and require('cargoEarth/earth').towWorldMoving())
end

local function stagedTick(dt)
  for tid, left in pairs(staged) do
    if left > 0 then
      left = left - dt
      staged[tid] = math.max(0, left)
      if left <= 0 then
        local o = scenetree.findObjectById(tid)
        if o then pcall(function() o:setActive(0) end) end
      end
    end
  end
end

-- dtSim: simulation time (the staged crumple runs in physics time: paused or slow motion holds the countdown)
function M.update(dt, dtSim)
  latchTick(dt or 0)
  stagedTick(dtSim or dt or 0)
  M.watchTick(dtSim or dt or 0)
  followTick(dt, dtSim)
  excuseTick(dt)
  local h = hitchWanted
  if not h then return end
  if not scenetree.findObjectById(h[1]) or not scenetree.findObjectById(h[2]) then hitchWanted = nil return end
  local trailer = scenetree.findObjectById(h[2])
  local before = trailer:getPosition()
  local done = hitchNow(h[1], h[2])
  h[3] = h[3] - 1
  if done ~= false or h[3] <= 0 then hitchWanted = nil end
  -- cars already on the deck (a restored load) move along with the trailer to the hitch
  if done and h[4] and #towed > 0 then
    local shift = trailer:getPosition() - before
    for _, tid in ipairs(towed) do
      local o = scenetree.findObjectById(tid)
      if o then
        local p = o:getPosition() + shift
        pcall(function() o:setPosition(p) end)
      end
    end
  end
end

-- Couple the trailer that is out to the player's vehicle (in the next frames). False when there is no trailer or car.
function M.hitch()
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  local o = obj()
  if not veh or not o then return false end
  hitchWanted, hitchFailed = { veh:getID(), o:getID(), M.HITCH_TRIES }, false
  return true
end
function M.hitching() return hitchWanted ~= nil end

local function backToPlayer(veh)
  if be and be.enterVehicle and veh then pcall(be.enterVehicle, be, 0, veh) end
end

-- The deck spots of the trailer that is out, one per car, and its direction. A spot is the middle of the deck at its
-- height: the trailer's box middle (not its position, which is at the drawbar end), moved back by the deck's offset,
-- and the deck height above the ground found under it. (The box top would be the raised ramps: cars fell from there.)
local function deckSpots(trailer, n)
  local pos, dir = trailer:getPosition(), trailer:getDirectionVector()
  dir.z = 0
  dir = dir:length() > 1e-3 and dir:normalized() or vec3(0, 1, 0)
  local m = kindOut and M.models[kindOut]
  local model = type(adopted) == 'string' and adopted or (m and m.model) or ''
  local deck = M.DECK[model] or M.DECK_DEFAULT
  local mid = vec3(pos.x, pos.y, pos.z)
  local okBox, box = pcall(function() return trailer:getSpawnWorldOOBB() end)
  if okBox and box then
    local okC, c = pcall(function() return box:getCenter() end)
    if okC and c then mid = vec3(c.x, c.y, c.z) end
  end
  mid = mid - dir * deck.back
  local floor = pos.z
  local d = castRayStatic(vec3(mid.x, mid.y, mid.z + 3), vec3(0, 0, -1), 20)
  if d and d < 20 then floor = mid.z + 3 - d end
  -- a trailer we have no numbers for (a modded one of your own): its deck measured from its nodes
  local h = deck.h
  if not M.DECK[model] then h = M.measuredDeck(trailer, dir, floor) or h end
  local spots = {}
  for i = 1, n do
    local along = n > 1 and (i == 1 and 3.2 or -3.2) or 0
    spots[i] = vec3(mid.x, mid.y, floor + h + M.DECK_LIFT) + dir * along
  end
  return spots, dir
end

M.deckSpotsFor = function(trailer, n) return deckSpots(trailer, n) end

-- The deck height above the ground (floor) of a trailer without numbers in M.DECK: the highest node near its middle
-- line in the middle third of its length (the deck surface; side rails, ramps and the drawbar left out). nil when the
-- game can't tell or the answer looks wrong (outside 0.3-2 m).
function M.measuredDeck(trailer, dir, floor)
  local ok, h = pcall(function()
    local pos = trailer:getPosition()
    local right = vec3(dir.y, -dir.x, 0)
    local count = trailer:getNodeCount()
    local lo, hi
    for i = 0, count - 1 do
      local a = vec3(trailer:getNodePosition(i)):dot(dir)
      lo, hi = lo and math.min(lo, a) or a, hi and math.max(hi, a) or a
    end
    if not lo then return nil end
    local third = (hi - lo) / 3
    local top
    for i = 0, count - 1 do
      local q = vec3(trailer:getNodePosition(i))
      local a = q:dot(dir)
      if a >= lo + third and a <= hi - third and math.abs(q:dot(right)) <= 0.6 then
        top = top and math.max(top, q.z) or q.z
      end
    end
    return top and (pos.z + top - floor) or nil
  end)
  if ok and type(h) == 'number' and h >= 0.3 and h <= 2 then return h end
  return nil
end
M.moveCarTo = function(o, p, dir) return moveCar(o, p, dir) end

-- New cars on the deck of the trailer that is out. How many were placed.
local function onDeck(trailer, cars, wrecks)
  local spots, dir = deckSpots(trailer, #cars)
  local placed = 0
  for i, carModel in ipairs(cars) do
    if spawnCar(carModel, spots[i], dir, wrecks and wrecks[i], true) then placed = placed + 1 end
  end
  return placed
end

-- Make sure the tow trailer for this kind is out (spawned behind the player when it is not). True, or false and why.
-- parked: left standing behind the player for the phone's Hitch (a borrowed trailer at the workshop).
local function towTrailer(kind, fresh, parked)
  if obj() and not fresh then return true end
  local model, config = M.towModel(kind)
  if not model then return false, 'this game has no ' .. tostring(kind) .. ' trailer' end
  M.models[kind] = { model = model, config = config }
  local ok, why = M.spawn(kind)
  if ok then
    kindOut = kind
    if not parked then M.hitch() end
  end
  return ok, why
end

-- The borrowed trailer at the workshop: spawned on the player's hitch (Jan: no separate step) once there is room
-- behind. True, or false and why.
function M.spawnBorrowed(kind)
  local room, why = M.roomBehind(kind)
  if not room then return false, M.noRoom(why) end
  return towTrailer(kind, true)
end

-- Is this vehicle id one of the models a tow trailer of this kind can be?
local function isTowModel(vid, kind)
  local o = scenetree.findObjectById(vid)
  local ok, model = pcall(function() return o and o:getJBeamFilename() end)
  if not ok or type(model) ~= 'string' then return false end
  -- the model this game uses for the kind (not every fallback: the small TSFB is its own kind, not a car trailer)
  local want = M.towModel(kind)
  if want == model then return true, model end
  return false
end

-- A car trailer (or flatbed) of the player's own, coupled to the player's vehicle now: its vehicle id and model.
function M.ownTowTrailer(kind)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  local couplings = veh and core_vehicles and core_vehicles.vehsCouplings and core_vehicles.vehsCouplings[veh:getID()]
  for vid, on in pairs(couplings or {}) do
    if on and vid ~= id then
      local yes, model = isTowModel(vid, kind)
      if yes then return vid, model end
    end
  end
end

-- ===== Your own trailers (cargoEarth/trailerpool) =====
-- Spawn your trailer behind the player's vehicle and put it on the hitch. model/config: its stock model and config
-- (a .pc name or a table); tow: its tow kind, whose model fallbacks are used (the small car trailer). lenM: its length
-- for the room check; swap: the trailer on the hitch is put back with another config (its stock load on or off), so the
-- room it stood in is free. True, or false and why.
function M.takePool(poolId, model, config, tow, lenM, swap)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not veh then return false, 'no player vehicle' end
  if tow then
    local m, c = M.towModel(tow)
    if not m then return false, 'this game has no ' .. tostring(tow) .. ' trailer' end
    if m ~= model or not config then model, config = m, c end
  end
  if not M.modelExists(model) then return false, 'this game has no ' .. tostring(model) .. ' trailer' end
  -- a load swap: the new trailer stands where the old one stood (not in line behind the truck: it may be at an angle)
  local at = nil
  if swap then
    local old = pool[poolId] and scenetree.findObjectById(pool[poolId])
    if old then at = { pos = old:getPosition(), dir = old:getDirectionVector() } end
  else
    local room, why = M.roomBehind(nil, lenM)
    if not room then return false, M.noRoom(why) end
  end
  -- the spot is checked before the trailer that is out goes (Codex: a failed swap left no trailer at all)
  local spot = at and at.pos or (veh:getPosition() - M.flatDir(veh:getDirectionVector()) * M.BEHIND_M)
  local okSpot, whySpot = trailerGround(spot, at and at.pos.z or veh:getPosition().z)
  if not okSpot then return false, M.noRoom(whySpot) end
  M.parkPool(poolId)
  local v, err, noRoom = spawnBehind(veh, model, config, at)
  if not v then return false, noRoom and M.noRoom(err) or err end
  pool[poolId] = v:getID()
  hitchWanted, hitchFailed = { veh:getID(), pool[poolId], M.HITCH_TRIES }, false
  return true
end

-- The vehicle id of your trailer that is out, or nil.
function M.poolVid(poolId)
  local vid = pool[poolId]
  if vid and not scenetree.findObjectById(vid) then pool[poolId], vid = nil, nil end
  return vid
end

-- Your trailers that are out: { [pool id] = vehicle id }.
function M.poolOut()
  local out = {}
  for pid in pairs(pool) do local vid = M.poolVid(pid) if vid then out[pid] = vid end end
  return out
end

-- Is your trailer on the player's hitch?
function M.poolCoupled(poolId, vehicleId)
  local vid = M.poolVid(poolId)
  return vid ~= nil and M.coupledIds(vehicleId, vid)
end

-- Metres from your trailer to the player's vehicle, or nil.
function M.poolDistance(poolId)
  local vid = M.poolVid(poolId)
  local o = vid and scenetree.findObjectById(vid)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not o or not veh then return nil end
  return (o:getPosition() - veh:getPosition()):length()
end

-- Put your trailer on the hitch again (it stands near you).
function M.hitchPool(poolId)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  local vid = M.poolVid(poolId)
  if not veh or not vid then return false end
  hitchWanted, hitchFailed = { veh:getID(), vid, M.HITCH_TRIES }, false
  return true
end

-- Your trailer goes back into its spot (or is stored where it was left): the vehicle is removed.
function M.parkPool(poolId)
  local vid = pool[poolId]
  pool[poolId] = nil
  local o = vid and scenetree.findObjectById(vid)
  if not o then return end
  if id == vid then removeTowed() id, adopted, kindOut = nil, false, nil end
  o:delete()
end

-- A career ends or another one is loaded: every trailer of yours that is out goes (the save keeps where it was).
function M.clearPool()
  for pid in pairs(pool) do M.parkPool(pid) end
  pool = {}
end

-- The game's damage number of your trailer, or nil.
function M.poolDamage(poolId)
  local vid = M.poolVid(poolId)
  local o = vid and map and map.objects and map.objects[vid]
  return o and tonumber(o.damage) or nil
end

-- A freight job uses your trailer that is out as its trailer: the containers are read and loaded there, and the job
-- never deletes it. True when it is out.
function M.adoptPool(poolId, model)
  local vid = M.poolVid(poolId)
  if not vid then return false end
  if id == vid then return true end
  local wanted = hitchWanted and hitchWanted[2] == vid and hitchWanted or nil   -- its hitch is still being tried
  M.remove()
  id, adopted, hitchWanted = vid, model or 'pool', wanted
  return true
end

-- Use the player's own coupled trailer for this tow job (it is never deleted). True when there is one.
function M.adopt(kind)
  local vid, model = M.ownTowTrailer(kind)
  if not vid then return false end
  M.remove()
  id, kindOut, adopted = vid, kind, model
  return true
end

-- Spawn a tow trailer behind the player's vehicle with the broken-down cars on its deck (brakes on, engine off).
-- True, or false and why.
function M.spawnTow(kind, cars, wrecks)
  local ok, why = towTrailer(kind, true)
  if not ok then return false, why end
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  local placed = onDeck(obj(), cars, wrecks)
  if hitchWanted then hitchWanted[4] = true end   -- these cars go along when the trailer is put on the hitch
  backToPlayer(veh)
  if placed < #cars then M.remove() return false, 'a broken-down car could not be spawned' end
  return true
end

M.ROADSIDE_SPOTS = { { 10, 0 }, { 5, 4 }, { 5, -4 }, { -6, 4 }, { -6, -4 } }   -- metres ahead, curb side of the player
M.leftHand = false    -- traffic keeps left here (core, from the country): the curb side is the left
M.CAR_GAP_M = 6.5     -- between two broken-down cars, one behind the other
M.LOAD_M = 30         -- the trailer must be this close to each car to load it

-- Is the line from a to b free of buildings, walls and trees (the static world)?
local function clear(a, b)
  local d = b - a
  local len = d:length()
  if len < 0.1 then return true end
  local hit = castRayStatic(a, d / len, len + 2.5)
  return not hit or hit >= len + 2.5
end

-- Where a car can stand on the ground at p, or nil when nothing solid is below.
-- refZ: the player's height. The ground must be near it (not a roof: Jan's test had a car land on a house) and have
-- room above for a car (no roof, balcony or overhang).
local function ground(p, refZ)
  refZ = refZ or p.z
  local top = refZ + 2.5
  local d = castRayStatic(vec3(p.x, p.y, top), vec3(0, 0, -1), 10)
  if not d or d >= 10 then return nil end
  local z = top - d
  if math.abs(z - refZ) > 1.5 then return nil end
  local up = castRayStatic(vec3(p.x, p.y, z + 0.2), vec3(0, 0, 1), 3)
  if up and up < 3 then return nil end
  return vec3(p.x, p.y, z + 0.5)
end

M.groundAt, M.vehicleIn, M.PARK_CMD = ground, vehicleIn, PARK_CMD   -- (cargoEarth/usedshow puts a seller's car down)

M.HIDE_UP_M = 500      -- staged cars are spawned this high above the player, out of sight
M.HIDE_AFTER_S = 2.5   -- and hidden (physics off) this long after, once their crumple is done
M.PLACE_M = 300        -- they are put by the road when the player is this close to the pickup...
M.PLACE_NEAR_M = 120   -- ...and either this close or slower than PLACE_SLOW_MS (Earth imports more when slow)
M.PLACE_SLOW_MS = 8.5

-- Spawn the broken-down cars for a job out of sight (high above the player) and crumple them there. True when they
-- are out (or already were).
function M.stageTowed(cars, wrecks)
  if #towed >= #cars and M.towedAlive() >= #cars then return true end
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not veh then return false end
  removeTowed()
  local pos = veh:getPosition()
  for i, carModel in ipairs(cars) do
    local p = vec3(pos.x + (i - 1) * 12, pos.y, pos.z + M.HIDE_UP_M)
    if not spawnCar(carModel, p, vec3(0, 1, 0), wrecks and wrecks[i], false, true) then removeTowed() return false end
    staged[towed[#towed]] = M.HIDE_AFTER_S
  end
  backToPlayer(veh)
  return true
end

function M.towedStaged() return next(staged) ~= nil and not placedOut end
function M.towedPlaced() return placedOut end

M.STEADY_S = 1          -- the ground at the spots must stay the same this long before cars go there
M.STEADY_DZ = 0.2       -- metres the ground may differ between two looks and still count as the same
M.WATCH_S = 3           -- a car just put down is watched this long
M.WATCH_JUMP_M = 1      -- and put back when it moved this far sideways (a mesh streamed in around it)...
M.WATCH_RISE_M = 2.5    -- ...or this far up or down (settling on its wheels is less)
M.WATCH_TRIES = 2

-- Has the ground at these spots stayed the same for STEADY_S (now: a clock in seconds)? The first look starts the wait.
function M.groundSteady(spots, now)
  now = now or os.clock()
  local key = {}
  for i, p in ipairs(spots) do key[i] = string.format('%.0f,%.0f', p.x, p.y) end
  key = table.concat(key, '|')
  local same = groundSeen and groundSeen.key == key
  if same then
    for i, p in ipairs(spots) do
      if math.abs((groundSeen.zs[i] or math.huge) - p.z) > M.STEADY_DZ then same = false break end
    end
  end
  if not same then
    local zs = {}
    for i, p in ipairs(spots) do zs[i] = p.z end
    groundSeen = { key = key, zs = zs, t = now }
    return false
  end
  return now - groundSeen.t >= M.STEADY_S
end

-- Watch a car that was just put down (by the road or by a spawn) and put it back if the world moves it.
function M.watchPlaced(tid, pos, dir)
  placedWatch[tid] = { pos = vec3(pos.x, pos.y, pos.z), dir = vec3(dir.x, dir.y, 0), left = M.WATCH_S, tries = M.WATCH_TRIES }
end

function M.unwatchPlaced(tid) placedWatch[tid] = nil end

local function watchTick(dt)
  for tid, w in pairs(placedWatch) do
    local o = scenetree.findObjectById(tid)
    if not o or loaded[tid] then placedWatch[tid] = nil
    else
      -- at most 0.1 s a frame: a stutter of seconds (a slow PC streaming Earth) must not end the watch in one frame
      w.left = w.left - math.min(dt or 0, 0.1)
      local d = o:getPosition() - w.pos
      local moved = math.sqrt(d.x * d.x + d.y * d.y)
      if (moved > M.WATCH_JUMP_M or math.abs(d.z) > M.WATCH_RISE_M) and w.tries > 0 then
        w.tries, w.left = w.tries - 1, M.WATCH_S
        local g = ground(vec3(w.pos.x, w.pos.y, w.pos.z), w.pos.z)
        local at = g and vec3(w.pos.x, w.pos.y, g.z - 0.5 + lowestBelow(o)) or w.pos
        moveKeep(o, at, w.dir)
        excuseLeft = math.max(excuseLeft, 2)
        log('I', 'cargoEarth', string.format('broken-down car moved %.1f m after it was put down: put back', moved))
      elseif w.left <= 0 then
        placedWatch[tid] = nil
      end
    end
  end
end
M.watchTick = watchTick

-- Put the staged cars by the road at world x, y (the pickup), one behind the other along the road, kept damaged.
-- refZ: a height near there (the player's). True when they stand there.
function M.placeTowed(x, y, refZ, now)
  if placedOut or not next(staged) then return placedOut end
  for _, tid in ipairs(towed) do if (staged[tid] or 0) > 0 then return false end end   -- still crumpling
  local marker = require('cargoEarth/marker')
  local ok, ex, ey, ez = pcall(marker.roadEdge, x, y, refZ, x, y, 80)
  local cx, cy = x, y
  if ok and ex then cx, cy = ex, ey end
  -- along the road: from the nearest road's direction, else north
  local dir = vec3(0, 1, 0)
  local okR, a, b = pcall(map.findClosestRoad, vec3(cx, cy, ez or refZ), 80)
  local nodes = okR and map.getMap() and map.getMap().nodes
  if nodes and nodes[a] and nodes[b] then
    local d = nodes[b].pos - nodes[a].pos
    d.z = 0
    if d:length() > 0.1 then dir = d:normalized() end
  end
  -- only on a known road: its height tells the road from a roof; else they are spawned at the stop (spawnRoadside)
  if not (ok and ex and ez) then return false end
  local skip = {}
  for _, tid in ipairs(towed) do skip[tid] = true end
  local spots = {}
  for i = 1, #towed do
    local p = vec3(cx, cy, ez) - dir * ((i - 1) * M.CAR_GAP_M)
    -- ground near the road's height with free headroom (not loaded yet, a roof or an overhang: not here), no vehicle
    local g = ground(p, ez)
    if not g or vehicleIn(g, dir, 2.6, 1.2, skip) then groundSeen = nil return false end
    spots[i] = vec3(g.x, g.y, g.z - 0.5)
  end
  if not M.groundSteady(spots, now) then return false end
  for i, tid in ipairs(towed) do
    local o = scenetree.findObjectById(tid)
    if not o then return false end
    pcall(function() o:setActive(1) end)
    local at = vec3(spots[i].x, spots[i].y, spots[i].z + lowestBelow(o))
    if not moveKeep(o, at, dir) then return false end
    M.watchPlaced(tid, at, dir)
  end
  placedOut, staged, groundSeen = true, {}, nil
  log('I', 'cargoEarth', string.format('broken-down cars put by the road (%d)', #towed))
  return true
end

-- The broken-down cars waiting by the road near the player (the trailer is spawned behind the player when it is not
-- out yet). Each spot is tried until one is clear of the static world: ahead of the player on the road they came by,
-- then to either side. True, or false and why.
function M.spawnRoadside(kind, cars, wrecks)
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  if not veh then return false, 'no player vehicle' end
  if not obj() then
    local room, whyNot = M.roomBehind(kind)
    if not room then return false, M.noRoom(whyNot) end
  end
  local ok, why = towTrailer(kind)
  if not ok then return false, why end
  if placedOut and M.towedAlive() >= #cars then return true end   -- already waiting by the road (M.placeTowed)
  removeTowed()
  local pos, dir = veh:getPosition(), veh:getDirectionVector()
  dir.z = 0
  dir = dir:length() > 1e-3 and dir:normalized() or vec3(0, 1, 0)
  local right = vec3(dir.y, -dir.x, 0)
  -- the spots' "right" is the curb side: on the left where traffic keeps left (set by core from the country)
  if M.leftHand then right = right * -1 end
  local eye = vec3(pos.x, pos.y, pos.z + 1)
  for _, spot in ipairs(M.ROADSIDE_SPOTS) do
    local spots = {}
    for i = 1, #cars do
      local p = pos + dir * (spot[1] + (i - 1) * M.CAR_GAP_M) + right * spot[2]
      local skip = { [veh:getID()] = true }
      if id then skip[id] = true end
      local g = clear(eye, vec3(p.x, p.y, pos.z + 1)) and not vehicleIn(p, dir, 2.6, 1.2, skip) and ground(p, pos.z)
      if not g then spots = nil break end
      spots[i] = g
    end
    if spots then
      for i, carModel in ipairs(cars) do
        if spawnCar(carModel, spots[i], dir, wrecks and wrecks[i]) then
          -- watched from where the game put it (its ref node, above the ground spot)
          local o = scenetree.findObjectById(towed[#towed])
          M.watchPlaced(towed[#towed], o and o:getPosition() or spots[i], dir)
        end
      end
      backToPlayer(veh)
      if #towed < #cars then removeTowed() return false, 'a broken-down car could not be spawned' end
      return true
    end
  end
  return false, 'no free spot by the road here: move on a little and stop again'
end

-- Are the waiting cars near the trailer (within maxM)? True, or false and why.
function M.towedNear(maxM)
  local trailer = obj()
  if not trailer then return false, 'The trailer is gone. Stop again here to bring it back.' end
  if #towed == 0 then return false, 'The broken-down car is gone. Stop again here to bring it back.' end
  for _, tid in ipairs(towed) do
    local o = scenetree.findObjectById(tid)
    if not o then return false, 'The broken-down car is gone. Stop again here to bring it back.' end
    if (o:getPosition() - trailer:getPosition()):length() > maxM then
      return false, 'Park the trailer next to the broken-down car first.'
    end
  end
  return true
end

-- Put the waiting cars on the trailer's deck: moved there, or (when the game cannot move them) spawned there again.
-- True, or false and why.
function M.loadTowed(cars, wrecks)
  local trailer = obj()
  if not trailer then return false, 'the trailer is gone' end
  local veh = getPlayerVehicle and getPlayerVehicle(0)
  local spots, dir = deckSpots(trailer, #cars)
  local moved = #towed == #cars
  for i, tid in ipairs(moved and towed or {}) do
    local o = scenetree.findObjectById(tid)
    if not (o and moveCar(o, spots[i], dir)) then moved = false break end
    loaded[tid] = true
    M.strap(tid)
    local frame = trailerFrame(trailer)
    remember(frame, o)
    lastTrailerPos = frame.pos
  end
  if moved then return true end
  removeTowed()
  local placed = onDeck(trailer, cars, wrecks)
  backToPlayer(veh)
  if placed < #cars then removeTowed() return false, 'a broken-down car could not be put on the trailer' end
  return true
end

-- Recover only the cars missing from their slots. Existing vehicles use the damage-preserving move.
function M.recoverTowed(cars, wrecks)
  local trailer = obj()
  local player = getPlayerVehicle and getPlayerVehicle(0)
  if not (trailer and player and M.coupled(player:getID())) then
    return false, 'Hitch the job trailer to your vehicle first.'
  end
  local spots, dir = deckSpots(trailer, #cars)
  local frame = trailerFrame(trailer)
  for i, model in ipairs(cars) do
    local tid = towed[i]
    local car = tid and scenetree.findObjectById(tid)
    if not car then
      if not spawnCar(model, spots[i], dir, wrecks and wrecks[i], true, false, i) then
        return false, 'Could not restore the missing car. Try again.'
      end
      if tid and tid ~= towed[i] then loaded[tid], deckPose[tid], restorePose[tid] = nil, nil, nil end
    end
  end
  for i, tid in ipairs(towed) do
    local car = scenetree.findObjectById(tid)
    if not car then return false, 'The car is unavailable. Try again.' end
    if (car:getPosition() - frame.pos):length() > require('cargoEarth/tow').ON_BOARD_M then
      local target = centred(car, spots[i], dir)
      target.z = spots[i].z + lowestBelow(car)
      if not moveKeep(car, target, dir) then return false, 'Could not reload the car. Try again.' end
      remember(frame, car)
      loaded[tid], lastTrailerPos = true, frame.pos
    end
    M.strap(tid)   -- putting them back on ties them down again
  end
  return true
end

-- Metres from the trailer to each towed car (nil for a car that is gone).
function M.towedDistances()
  local out, trailer = {}, obj()
  for i, tid in ipairs(towed) do
    local o = scenetree.findObjectById(tid)
    out[i] = (o and trailer) and (o:getPosition() - trailer:getPosition()):length() or nil
  end
  return out
end

-- The damage on the towed cars together (BeamNG's own damage value per vehicle).
function M.towedDamage()
  local sum = 0
  for _, tid in ipairs(towed) do
    local info = map and map.objects and map.objects[tid]
    sum = sum + (info and tonumber(info.damage) or 0)
  end
  return sum
end

function M.towedCount() return #towed end

-- How many of the towed cars still exist in the world (a deleted one keeps its id in the list).
function M.towedAlive()
  local n = 0
  for _, tid in ipairs(towed) do if scenetree.findObjectById(tid) then n = n + 1 end end
  return n
end

return M

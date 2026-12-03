-- luacheck: read globals quatFromDir
-- cargoEarth/usedshow: a used car for sale standing by the road at its seller's address (cargoEarth/usedsale), put
-- there like a tow job's broken-down car. Safety (Jan, 2026-12-03): only on a streamed road's curb, on ground near
-- the road's height with free headroom (not in or on a building), with no other vehicle there (parked cars, traffic,
-- you), and the ground has to stay the same for STEADY_S (Earth still loading). Watched for a few seconds after it is
-- put down. Spawned early, like a tow car (Jan: spawning lags the game): hidden high above you the moment you press
-- Route to the seller (only a seller you routed to gets a car), physics off, and only moved to the curb when you are
-- close or slow. Driven away from (HIDE_M, or a teleport), it goes back up out of sight: no new spawn when you come
-- back. It is only something to look at: buying it turns your car into it there (core). It is taken away when the
-- hold ends, the listing is gone or bought, you route to another seller, or you look at it (a test drive).
local M = {}

M.STEADY_S = 1
M.STEADY_DZ = 0.2
M.ALONG = { 0, 7, -7, 14, -14, 21, -21 }   -- metres along the road from the address when that spot is taken
M.LIFT_M = 0.3
M.HIDE_UP_M = 500      -- staged this high above you, out of sight
M.HIDE_AFTER_S = 2     -- and its physics turned off this long after

local shown        -- { id = listing id, vid, staged = true | nil, hideAt, pos, dir }
local seen         -- { key, z, t }: the ground at the spot tried last, for the steady check

local function obj() return shown and shown.vid and scenetree.findObjectById(shown.vid) or nil end

function M.id() return shown and shown.id or nil end
function M.vid() return shown and shown.vid or nil end
function M.model() return shown and shown.model or nil end

-- A car left over from before a Lua reload: found by its name (only the seller's car gets it, so nothing else can
-- be deleted by mistake; a level change deletes the car and the name with it).
M.NAME = 'cargoEarthUsedSeller'
function M.removeStray()
  local o = scenetree.findObject and scenetree.findObject(M.NAME)
  if not o then return end
  local okI, id = pcall(function() return o:getID() end)
  if okI and shown and shown.vid == id then return end
  pcall(function() o:delete() end)
end
function M.placed() return shown ~= nil and not shown.staged end
-- Where it stands now (read from the car: Earth may have moved the world's origin since it was put down).
function M.pose()
  local o = obj()
  if not o or shown.staged then return nil end
  local pos, dir = o:getPosition(), vec3(o:getDirectionVector())
  dir.z = 0
  dir = dir:length() > 1e-3 and dir:normalized() or shown.dir
  return { pos = vec3(pos.x, pos.y, pos.z + M.LIFT_M), dir = dir }
end

function M.remove()
  local o = obj()
  if o then pcall(function() o:delete() end) end
  shown, seen = nil, nil
end

-- Still there? (A level change or the game's own cleanup can delete it.)
function M.alive()
  if not shown then return false end
  if not obj() then shown = nil return false end
  return true
end

local function steady(p, now)
  local key = string.format('%.0f,%.0f', p.x, p.y)
  if not seen or seen.key ~= key or math.abs(seen.z - p.z) > M.STEADY_DZ then
    seen = { key = key, z = p.z, t = now }
    return false
  end
  return now - seen.t >= M.STEADY_S
end

-- Spawn listing `l` (model, key) hidden high above the player. True when it is out (or already was).
function M.stage(l, now)
  if shown and shown.id == l.id and M.alive() then return true end
  if shown then M.remove() end
  local player = getPlayerVehicle and getPlayerVehicle(0)
  if not player then return false end
  local pos = player:getPosition()
  local cfg = l.key and (l.key:find('%.pc$') and l.key or ('vehicles/' .. l.model .. '/' .. l.key .. '.pc')) or nil
  local okS, v = pcall(core_vehicles.spawnNewVehicle, l.model, { config = cfg,
    pos = vec3(pos.x, pos.y, pos.z + M.HIDE_UP_M), rot = quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1)),
    autoEnterVehicle = false, vehicleName = M.NAME })
  if be and be.enterVehicle then pcall(be.enterVehicle, be, 0, player) end
  if not okS or not v then return false end
  if v.getName and v:getName() ~= M.NAME then pcall(function() v:setName(M.NAME) end) end
  v:queueLuaCommand(require('cargoEarth/trailers').PARK_CMD)
  shown, seen = { id = l.id, vid = v:getID(), model = l.model, staged = true, hideAt = now + M.HIDE_AFTER_S }, nil
  log('I', 'cargoEarth', 'used car for sale staged: ' .. tostring(l.name))
  return true
end

-- Back up out of sight above the player, physics off (you drove away from the seller).
function M.unplace()
  local o = obj()
  local player = getPlayerVehicle and getPlayerVehicle(0)
  if not (o and player and shown) or shown.staged then return end
  local pos = player:getPosition()
  require('cargoEarth/trailers').unwatchPlaced(shown.vid)   -- (else the watch puts it back on the curb)
  pcall(function()
    o:setPositionRotation(pos.x, pos.y, pos.z + M.HIDE_UP_M, 0, 0, 0, 1)
    o:setActive(0)
  end)
  shown.staged, shown.hideAt, shown.pos = true, nil, nil
  seen = nil
end

-- A staged car's physics off once it has settled up there (no lag, nothing to fall on).
function M.tick(now)
  if shown and shown.staged and shown.hideAt and now >= shown.hideAt and M.alive() then
    local o = obj()
    pcall(function() o:setActive(0) end)
    shown.hideAt = nil
  end
end

-- Move the staged car for listing `l` to the road at world x, y (the address' curb; door: the house, for the road
-- side). refZ: a height near there. True once it stands there; false while it waits for a safe spot (call again).
function M.place(l, x, y, refZ, doorX, doorY, now)
  if not (shown and shown.id == l.id and M.alive()) then return false end   -- stage it first
  if not shown.staged then return true end
  local trailers = require('cargoEarth/trailers')
  local marker = require('cargoEarth/marker')
  local ok, cx, cy, cz = pcall(marker.roadEdge, x, y, refZ, doorX or x, doorY or y, 80)
  if not (ok and cx and cz) then return false end   -- no streamed road there yet
  local dir = vec3(0, 1, 0)
  local okR, a, b = pcall(map.findClosestRoad, vec3(cx, cy, cz), 80)
  local nodes = okR and map.getMap() and map.getMap().nodes
  if nodes and nodes[a] and nodes[b] then
    local d = nodes[b].pos - nodes[a].pos
    d.z = 0
    if d:length() > 0.1 then dir = d:normalized() end
  end
  for _, along in ipairs(M.ALONG) do
    local p = vec3(cx, cy, cz) + dir * along
    local g = trailers.groundAt(p, cz)
    if g and not trailers.vehicleIn(g, dir, 2.6, 1.2, {}) then
      if not steady(g, now) then return false end
      local o = obj()
      local at = vec3(g.x, g.y, g.z + M.LIFT_M)
      -- (setPositionRotation turns a vehicle around: the rotation is reversed, as the game's own callers do)
      local rot = quatFromDir(-dir, vec3(0, 0, 1))
      local okM = pcall(function()
        o:setActive(1)
        o:setPositionRotation(at.x, at.y, at.z, rot.x, rot.y, rot.z, rot.w)
      end)
      if not okM then return false end
      o:queueLuaCommand(trailers.PARK_CMD)
      shown.staged, shown.hideAt, shown.pos, shown.dir = nil, nil, at, dir
      trailers.watchPlaced(shown.vid, at, dir)
      log('I', 'cargoEarth', 'used car for sale put by the road: ' .. tostring(l.name))
      return true
    end
  end
  seen = nil
  return false
end

-- Move the player's vehicle to where the car for sale stood (after buying it there turned your car into it).
function M.moveInto(pose)
  local v = getPlayerVehicle and getPlayerVehicle(0)
  if not (v and pose and pose.pos) then return false end
  -- (setPositionRotation turns a vehicle around: the rotation is reversed, as the game's own callers do)
  local rot = quatFromDir(-pose.dir, vec3(0, 0, 1))
  return pcall(function() v:setPositionRotation(pose.pos.x, pose.pos.y, pose.pos.z, rot.x, rot.y, rot.z, rot.w) end)
end

return M

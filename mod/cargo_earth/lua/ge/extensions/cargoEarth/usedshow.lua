-- luacheck: read globals quatFromDir
-- cargoEarth/usedshow: a used car for sale standing by the road at its seller's address (cargoEarth/usedsale), put
-- there like a tow job's broken-down car. Safety (Jan, 2026-12-03): only on a streamed road's curb, on ground near
-- the road's height with free headroom (not in or on a building), with no other vehicle there (parked cars, traffic,
-- you), and the ground has to stay the same for STEADY_S (Earth still loading). Watched for a few seconds after it is
-- put down. It is only something to look at: buying it turns your car into it there (core), and it is taken away
-- when you drive off or teleport (HIDE_M), when the listing is gone or bought, or when you look at it (a test drive).
local M = {}

M.STEADY_S = 1
M.STEADY_DZ = 0.2
M.ALONG = { 0, 7, -7, 14, -14, 21, -21 }   -- metres along the road from the address when that spot is taken
M.LIFT_M = 0.3

local shown        -- { id = listing id, vid, pos, dir } once it stands there
local seen         -- { key, z, t }: the ground at the spot tried last, for the steady check

local function obj() return shown and shown.vid and scenetree.findObjectById(shown.vid) or nil end

function M.id() return shown and shown.id or nil end
-- Where it stands now (read from the car: Earth may have moved the world's origin since it was put down).
function M.pose()
  local o = obj()
  if not o then return nil end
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

-- Put listing `l` (model, key) by the road at world x, y (the address' curb; door: the house, for the road side).
-- refZ: a height near there. True once it stands there; false while it waits for a safe spot (call again).
function M.place(l, x, y, refZ, doorX, doorY, now)
  if shown and shown.id == l.id and M.alive() then return true end
  if shown then M.remove() end   -- (another listing's car; seen, the steady check, is kept between tries)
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
      local player = getPlayerVehicle and getPlayerVehicle(0)
      local cfg = l.key and (l.key:find('%.pc$') and l.key or ('vehicles/' .. l.model .. '/' .. l.key .. '.pc')) or nil
      local at = vec3(g.x, g.y, g.z + M.LIFT_M)
      local okS, v = pcall(core_vehicles.spawnNewVehicle, l.model, { config = cfg, pos = at,
        rot = quatFromDir(dir, vec3(0, 0, 1)), autoEnterVehicle = false })
      if player and be and be.enterVehicle then pcall(be.enterVehicle, be, 0, player) end
      if not okS or not v then return false end
      v:queueLuaCommand(trailers.PARK_CMD)
      shown = { id = l.id, vid = v:getID(), pos = at, dir = dir }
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

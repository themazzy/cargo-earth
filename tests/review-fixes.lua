-- Jan's job review (2026-11-30): freight follows the real road, BeamNG.Earth places stand in for the helper, trailers
-- and wrecks only go where there is room and steady ground, left-hand traffic, measured decks.

-- roadfix: once per leg, only upwards, pay capped, company pay untouched, free cancel on a far longer road
local roadfix = require('cargoEarth/roadfix')
local job = { haul = { tier = 'semi' }, km = 26, pickupKm = 2, pay = 1000, minutes = 60 }
assert(roadfix.applies(job))
assert(not roadfix.applies({ kind = 'food', haul = {} }) and not roadfix.applies({ haul = {}, route = {} }))
assert(roadfix.apply(job, 'delivery', 28, 0, 55) == nil, 'within 15 %: nothing changes')
assert(job.minutes == 60 and job.pay == 1000 and job.roadFix.delivery)
assert(roadfix.apply(job, 'delivery', 80, 0, 55) == nil, 'once per leg')
job = { haul = { tier = 'semi' }, km = 26, pickupKm = 2, pay = 1000, minutes = 60 }
local r = roadfix.apply(job, 'delivery', 52, 0, 55)
assert(r and r.minutes == 29 and r.pay == 800 and job.pay == 1800 and job.km == 52 and job.plannedKm == 26, 'double road: +29 min, +80 %')
assert(not r.freeCancel)
job = { haul = { tier = 'semi' }, km = 20, pay = 1000, minutes = 60 }
r = roadfix.apply(job, 'delivery', 70, 0, 55)
assert(r.pay == 800 and r.freeCancel and job.freeCancel, 'pay capped at twice the plan; free cancel past 2.5x')
job = { haul = { tier = 'van' }, km = 20, pay = 1000, minutes = 60, companyShift = 'x' }
r = roadfix.apply(job, 'delivery', 40, 0, 40)
assert(r.pay == 0 and job.pay == 1000 and r.minutes == 30, 'company work: only the time follows the road')
job = { haul = { tier = 'semi' }, km = 20, pickupKm = 5, pay = 1000, minutes = 60 }
r = roadfix.apply(job, 'pickup', 13, 0, 55)
assert(r.pay == 0 and r.minutes == 8 and job.pay == 1000, 'the pickup leg: time only')
assert(roadfix.say('delivery', { minutes = 29, pay = 800, freeCancel = true }, 52):find('cancel this job for free', 1, true))

-- earthplaces: Earth's places become a helper area; pending answers wait, pages follow, a failure retries later
local ep = require('cargoEarth/earthplaces')
local a = ep.area('500_144', {
  { id = 'r1', name = 'Pizza Roma', category = 'pizza_restaurant', lat = 50.01, lon = 14.41 },
  { id = 'r2', name = 'Bistro', category = 'restaurant', lat = 50.02, lon = 14.42 },
  { id = 'f1', name = 'Shell', category = 'gas_station', lat = 50.03, lon = 14.43 },
  { id = 'h1', name = 'Hotel Ruze', category = 'hotel', lat = 50.04, lon = 14.44 },
  { id = 'w1', name = 'Big Logistics', category = 'logistics_service', lat = 50.05, lon = 14.45 },
  { id = 'x1', name = 'Closed shop', category = 'hardware_store', lat = 50.05, lon = 14.45, open = 'permanently_closed' },
  { id = 'n1', name = '', category = 'restaurant', lat = 50, lon = 14 },
})
assert(#a.restaurants == 1 and a.restaurants[1][7] == 'other' and a.restaurants[1][6] == 'Bistro', 'food by category')
assert(#a.fuel == 1 and a.fuel[1][5] == 'f')
assert(#a.autos == 1 and a.autos[1][5] == 't', 'a hotel is a taxi destination')
assert(#a.depots == 1 and a.depots[1].t == 'yard', 'a logistics firm is a workplace')
assert(a.depots[1].k == 'logistics', 'a logistics firm gets its freight catalogue type')
local unsure = ep.area('k', {
  { id = 'u1', name = 'Maybe Bistro', category = 'restaurant', lat = 50, lon = 14, confidence = 0.4 },
  { id = 'u2', name = 'Maybe Shell', category = 'gas_station', lat = 50, lon = 14, confidence = 0.6 },
  { id = 'u3', name = 'Maybe Yard', category = 'warehouse', lat = 50, lon = 14, confidence = 0.4 },
  { id = 'u4', name = 'Sure Bistro', category = 'restaurant', lat = 50, lon = 14, confidence = 0.9 },
})
assert(#unsure.restaurants == 1 and unsure.restaurants[1][6] == 'Sure Bistro', 'unsure restaurants are left out')
assert(#unsure.fuel == 1 and #unsure.depots == 0, 'a filling station needs less confidence than a workplace')
for _, rows in pairs(unsure.tiles) do assert(#rows == 0, 'unsure places take no orders') end
local customers = 0
for _, rows in pairs(a.tiles) do customers = customers + #rows end
assert(customers == 3, 'named places that are not pickups take orders: ' .. customers)
local state, got, calls = {}, {}, {}
local function places(lat, lon, opts, cb)
  calls[#calls + 1] = { opts = opts, cb = cb }
  return #calls
end
assert(not ep.tick(state, 0, 50.01, 14.41, false, places, function(x) got[#got + 1] = x end), 'helper fine: not used')
assert(ep.tick(state, 0, 50.01, 14.41, true, places, function(x) got[#got + 1] = x end))
assert(#calls == 1 and calls[1].opts.radius == 3000)
calls[1].cb({ places = {}, pending = true })
assert(#got == 0, 'an empty pending answer waits for the full one')
calls[1].cb({ places = { { id = 'r', name = 'Cafe', category = 'cafe', lat = 50.01, lon = 14.41 } }, next = 'c2' })
assert(#calls == 2 and calls[2].opts.cursor == 'c2', 'the next page is asked')
calls[2].cb({ places = { { id = 'h', name = 'Hotel', category = 'hotel', lat = 50.011, lon = 14.411 } } })
assert(#got == 1 and got[1].key == ep.key(50.01, 14.41) and #got[1].restaurants == 1 and #got[1].autos == 1)
ep.tick(state, 5, 50.01, 14.41, true, places, function() end, function() return true end)
assert(#calls == 2, 'a cell that came is not asked again')
ep.tick(state, 6, 50.06, 14.41, true, places, function() end, function() return true end)
assert(#calls == 3 and calls[3].opts.radius == 3000, 'driving 5 km on asks round the new spot')
calls[3].cb({ places = {} })
ep.tick(state, 7, 50.01, 14.41, true, places, function() end, function() return false end)
assert(#calls == 4, 'a cell whose data was dropped is asked again')
-- a pending answer with places (Earth still fetching cells; maybe never, on a dropped connection) is used meanwhile,
-- and the full answer replaces it
state, calls, got = {}, {}, {}
ep.tick(state, 20, 50.21, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
calls[1].cb({ places = { { id = 'p', name = 'Cafe', category = 'cafe', lat = 50.21, lon = 14.41 } }, pending = true })
assert(#got == 1 and #got[1].restaurants == 1, 'what Earth has now is used')
calls[1].cb({ places = { { id = 'p', name = 'Cafe', category = 'cafe', lat = 50.21, lon = 14.41 },
  { id = 'q', name = 'Pizza', category = 'restaurant', lat = 50.211, lon = 14.41 } } })
assert(#got == 2 and got[2].release ~= got[1].release and #got[2].restaurants == 2, 'the full answer replaces it')
-- an ask that ran out of time (Earth answers up to 2 minutes later) and was asked again: its late answer lands for its
-- cell but does not end the newer ask, so no third ask starts beside it
state, calls, got = {}, {}, {}
ep.tick(state, 30, 50.31, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
ep.tick(state, 200, 50.41, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
assert(#calls == 2, 'after 160 s a new spot is asked')
calls[1].cb({ places = { { id = 'o', name = 'Cafe', category = 'cafe', lat = 50.31, lon = 14.41 } } })
assert(#got == 1 and state.asking == 200, 'the late answer is used, the newer ask still runs')
ep.tick(state, 201, 50.51, 14.41, true, places, function() end, function() return true end)
assert(#calls == 2, 'nothing asked beside the running ask')
-- the same cell asked again after a timeout: the newer full answer stays, the old late one is dropped (review)
state, calls, got = {}, {}, {}
ep.tick(state, 300, 50.61, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
ep.tick(state, 470, 50.61, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
assert(#calls == 2, 'asked again after 160 s')
calls[2].cb({ places = { { id = 'n1', name = 'Cafe', category = 'cafe', lat = 50.61, lon = 14.41 },
  { id = 'n2', name = 'Pizza', category = 'restaurant', lat = 50.611, lon = 14.41 } } })
calls[1].cb({ places = {} })
assert(#got == 1 and #got[1].restaurants == 2 and state.done[ep.key(50.61, 14.41)].ok, 'the old empty answer changes nothing')
-- an empty answer that took long waits RETRY_S from when it came
state, calls = {}, {}
ep.tick(state, 600, 50.71, 14.41, true, places, function() end, function() return true end)
ep.tick(state, 700, 50.71, 14.41, true, places, function() end, function() return true end)
calls[1].cb({ places = {} })
ep.tick(state, 720, 50.71, 14.41, true, places, function() end, function() return true end)
assert(#calls == 1, 'not asked again right away: ' .. #calls)
-- a neighbour that shared places with a dropped cell is asked again too, as a new release that replaces it (Codex)
state = {}
calls, got = {}, {}
ep.tick(state, 10, 50.01, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
calls[1].cb({ places = { { id = 'r', name = 'Cafe', category = 'cafe', lat = 50.01, lon = 14.41 } } })
ep.tick(state, 11, 50.01, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
assert(#calls == 1)
ep.dropped(state, ep.key(50.03, 14.41))
ep.tick(state, 12, 50.01, 14.41, true, places, function(x) got[#got + 1] = x end, function() return true end)
assert(#calls == 2, 'a neighbour of a dropped cell is asked again')
calls[2].cb({ places = { { id = 'r', name = 'Cafe', category = 'cafe', lat = 50.01, lon = 14.41 } } })
assert(#got == 2 and got[1].key == got[2].key and got[1].release ~= got[2].release, 'the new answer is a new release')
ep.dropped(state, ep.key(50.5, 14.41))
ep.tick(state, 13, 50.01, 14.41, true, places, function() end, function() return true end)
assert(#calls == 2, 'a far cell dropped changes nothing here')

-- trailers: ground near the truck's height, no roof; steady ground; room for a swap; measured deck
local Vector = {}
Vector.__index = Vector
function vec3(x, y, z)
  if type(x) == 'table' then return vec3(x.x, x.y, x.z) end
  return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, Vector)
end
function Vector.__add(p, q) return vec3(p.x + q.x, p.y + q.y, p.z + q.z) end
function Vector.__sub(p, q) return vec3(p.x - q.x, p.y - q.y, p.z - q.z) end
function Vector.__mul(p, k) return vec3(p.x * k, p.y * k, p.z * k) end
function Vector.__unm(p) return vec3(-p.x, -p.y, -p.z) end
function Vector:dot(q) return self.x * q.x + self.y * q.y + self.z * q.z end
function Vector:length() return math.sqrt(self:dot(self)) end
function Vector:normalized() return self * (1 / self:length()) end
log = log or function() end
package.loaded['cargoEarth/trailers'] = nil
local trailers = require('cargoEarth/trailers')
local world = { ground = 0, roof = nil, wall = nil }
-- world.slope: the ground rises this many metres per metre towards -y (a truck facing downhill along +y);
-- world.box: something solid world.box.h high from y = world.box.y on (its top looks like ground from above);
-- world.wall: a wall round the spot, world.wall metres from (0, 0), up to world.wallTop (no top when nil)
local function groundAt(x, y)
  local g = world.ground + (world.slope or 0) * -y
  if world.box and y <= world.box.y then g = g + world.box.h end
  if world.bar and y <= world.bar.y and y > world.bar.y - world.bar.w then g = g + world.bar.h end
  return g
end
castRayStatic = function(from, dir, maxLen)
  if dir.z < -0.9 then
    if world.roof and from.z > world.roof then return from.z - world.roof end
    return from.z - groundAt(from.x, from.y)
  elseif dir.z > 0.9 then
    return world.roof and world.roof > from.z and world.roof - from.z or nil
  end
  for t = 0, (maxLen or 50), 0.05 do
    local p = from + dir * t
    if p.z < groundAt(p.x, p.y) then return t end
    if world.wall and math.sqrt(p.x * p.x + p.y * p.y) >= world.wall and p.z < (world.wallTop or math.huge) then return t end
  end
  return nil
end
assert(trailers.trailerGround(vec3(0, -16, 1), 1) == 0, 'ground behind the truck')
world.roof = 4
local z, why = trailers.trailerGround(vec3(0, -16, 1), 1)
assert(not z and why:find('roof'), 'a roof or bridge over the spot: not there (' .. tostring(why) .. ')')
world.roof = 8
assert(trailers.trailerGround(vec3(0, -16, 1), 1) == 0, 'a high bridge 8 m up is fine (the old ray from 20 m landed on it)')
world.roof = 2.2
z, why = trailers.trailerGround(vec3(0, -16, 1), 1)
assert(not z and why:find('roof'), 'a low carport roof under the ray start is not ground (' .. tostring(z) .. ')')
world.roof = nil
world.ground = -6
assert(not trailers.trailerGround(vec3(0, -16, 1), 1), 'ground far below the truck (a road under a bridge): not there')
world.ground = 0
assert(trailers.noRoom('a wall'):find('^No room'))

-- parked facing downhill (12 %): the rising road behind is not a wall (a flat ray 1 m up hit it within 18 m)
world.slope = 0.12
assert(trailers.wallAlong(vec3(0, -2, 1), vec3(0, -1, 0), 16, 1) == false, 'a slope behind is not a wall')
world.slope = nil
-- a very steep street (30 %), measured from under the truck as roomBehind does: still a road
world.slope = 0.30
assert(trailers.wallAlong(vec3(0, 0, 0.7), vec3(0, -1, 0), 22, 0.7) == false, 'a 30 % street is not a wall')
world.slope = 0.18
assert(trailers.wallAlong(vec3(0, 0, 0.7), vec3(0, -1, 0), 2.4 + 14, 0.7) == false, 'parked facing downhill on 18 %: room behind')
world.slope = nil
-- a low concrete barrier, 0.9 m high and 0.4 m thick, between two samples: the low ray finds it
world.bar = { y = -7.1, w = 0.4, h = 0.9 }
assert(trailers.wallAlong(vec3(0, 0, 0.7), vec3(0, -1, 0), 18, 0.7) == true, 'a low barrier 7 m behind is in the way')
world.bar = nil
world.wall = 5
assert(trailers.wallAlong(vec3(0, -2, 1), vec3(0, -1, 0), 16, 1) == true, 'a real wall 5 m behind is')
world.wall = nil
-- a 2 m high block at the far end: its top is not ground that lifts the ray over it (Codex)
world.box = { y = -14, h = 2 }
assert(trailers.wallAlong(vec3(0, -2, 1), vec3(0, -1, 0), 16, 1) == true, 'a low block 12 m behind is in the way')
world.box = { y = -14, h = 0.3 }
assert(trailers.wallAlong(vec3(0, -2, 1), vec3(0, -1, 0), 16, 1) == false, 'a curb is not')
world.box = nil
-- parked under a carport roof 3 m up, a wall 5 m behind: the samples find the ground, not the roof (Codex)
world.roof, world.wall, world.wallTop = 3, 5, 3
assert(trailers.wallAlong(vec3(0, -2, 1), vec3(0, -1, 0), 16, 1) == true, 'a wall under a roof is still a wall')
world.wall, world.wallTop = nil, nil
assert(trailers.wallAlong(vec3(0, -2, 1), vec3(0, -1, 0), 16, 1) == false, 'a roof alone is not a wall')
world.roof = nil

-- a stock-load swap under a low roof keeps the trailer it has (Codex)
local deleted = false
local oldTrailer = { getID = function() return 77 end, getPosition = function() return vec3(0, -10, 1) end,
  getDirectionVector = function() return vec3(0, 1, 0) end, delete = function() deleted = true end }
scenetree = { findObjectById = function(vid) return vid == 77 and oldTrailer or nil end }
local truck = { getID = function() return 1 end, getPosition = function() return vec3(0, 0, 1) end,
  getDirectionVector = function() return vec3(0, 1, 0) end }
getPlayerVehicle = function() return truck end
core_vehicles = { spawnNewVehicle = function() return { getID = function() return 78 end } end,
  getModel = function() return { model = {} } end }
trailers.modelExists = function() return true end
local spawned = core_vehicles.spawnNewVehicle
core_vehicles.spawnNewVehicle = function() return oldTrailer end
assert(trailers.takePool('own1', 'flatbed', nil, nil, 14, false) == true, 'taken out on open ground')
core_vehicles.spawnNewVehicle = spawned
world.roof = 4
local swapped, swapWhy = trailers.takePool('own1', 'flatbed', nil, nil, 14, true)
assert(not swapped and swapWhy:find('^No room') and not deleted, 'a swap that cannot stand there leaves the trailer out')
world.roof = nil

-- a world rebase right after a wreck is put down is not a jump to undo (Codex)
local wreckPos, wreckMoved = vec3(5, 5, 1), false
local wreck = { getPosition = function() return wreckPos end }
local findObj = scenetree.findObjectById
scenetree.findObjectById = function(vid) return vid == 90 and wreck or findObj(vid) end
local moveKeepWas = trailers.moveKeep
trailers.watchPlaced(90, wreckPos, vec3(0, 1, 0))
wreckPos = vec3(-995, 5, 1)          -- Earth shifted the origin by 1 km
trailers.onRebased()
local okW = pcall(trailers.watchTick, 0.1)
assert(okW and (wreck:getPosition() - vec3(-995, 5, 1)):length() < 1e-6 and not wreckMoved, 'rebase: the wreck stays where the world put it')
-- a stutter of 5 s in one frame does not end the watch: a jump on the next frame is still put back
local putBack = false
local wreck2 = { getPosition = function() return wreckPos end }
scenetree.findObjectById = function(vid) return vid == 91 and wreck2 or findObj(vid) end
trailers.watchPlaced(91, vec3(0, 0, 1), vec3(0, 1, 0))
wreckPos = vec3(0, 0, 1)
assert(pcall(trailers.watchTick, 5))
wreckPos = vec3(6, 0, 1)
local logWas = log
log = function(_, _, msg) if tostring(msg):find('put back', 1, true) then putBack = true end end
pcall(trailers.watchTick, 0.02)
log = logWas
assert(putBack, 'still watched after a long frame')
scenetree.findObjectById = findObj
wreckPos = vec3(-995, 5, 1)
-- settling a little on its wheels is not a jump
trailers.watchPlaced(90, wreckPos, vec3(0, 1, 0))
wreckPos = vec3(-995, 5, 0.2)
assert(pcall(trailers.watchTick, 0.1), 'settling 0.8 m down is left alone')
scenetree.findObjectById, trailers.moveKeep = findObj, moveKeepWas

local spots = { vec3(10, 0, 1), vec3(16, 0, 1) }
assert(not trailers.groundSteady(spots, 100), 'first look starts the wait')
assert(not trailers.groundSteady(spots, 100.5))
assert(trailers.groundSteady(spots, 101.1), 'the same ground for a second: steady')
spots[2] = vec3(16, 0, 3)
assert(not trailers.groundSteady(spots, 102), 'a mesh came in: the wait starts again')

local function veh(id, p, dir)
  return { getID = function() return id end, getPosition = function() return vec3(p) end,
    getDirectionVector = function() return vec3(dir) end, getSpawnWorldOOBB = function() error('none') end }
end
local player = veh(1, vec3(0, 0, 1), vec3(0, 1, 0))
local others = {}
getPlayerVehicle = function() return player end
getAllVehicles = function() local l = { player } for _, o in ipairs(others) do l[#l + 1] = o end return l end
world.wall = nil
assert(trailers.roomForSwap(12.5), 'open space: room for a bus')
others[1] = veh(2, vec3(0, 6, 1), vec3(0, 1, 0))
assert(not trailers.roomForSwap(12.5), 'a parked car 6 m ahead: no room for a bus')
assert(trailers.roomForSwap(6), 'but room for a van')
others[1] = veh(2, vec3(2.6, 0, 1), vec3(0, 1, 0))
assert(trailers.roomForSwap(12.5), 'a car in the next parking bay is not in the way')
others[1] = veh(5, vec3(0, -5, 1), vec3(0, 1, 0))
core_vehicles.vehsCouplings = { [1] = { [5] = true } }
assert(trailers.roomForSwap(12.5), 'your own coupled trailer does not count')
core_vehicles.vehsCouplings = nil
others = {}
world.wall = 4
local ok, wwhy = trailers.roomForSwap(12.5)
assert(not ok and wwhy:find('wall'), 'a wall 4 m away')
world.wall = nil

local nodes = {}
for x = -1, 1, 0.5 do
  for y = -4, 4, 1 do nodes[#nodes + 1] = vec3(x, y, 0.7) end   -- the deck at 0.7 above the position
end
nodes[#nodes + 1] = vec3(0, 4.5, 1.6)    -- a ramp end (outside the middle third)
nodes[#nodes + 1] = vec3(1.0, 0, 1.4)    -- a side rail (off the middle line)
local trailer = { getPosition = function() return vec3(0, 0, 0.5) end, getNodeCount = function() return #nodes end,
  getNodePosition = function(_, i) return nodes[i + 1] end }
local h = trailers.measuredDeck(trailer, vec3(0, 1, 0), 0)
assert(h and math.abs(h - 1.2) < 1e-6, 'deck measured from the middle nodes: ' .. tostring(h))

-- left-hand traffic
local borders = require('cargoEarth/borders')
assert(borders.leftHand('GB') and borders.leftHand('JP') and not borders.leftHand('CZ') and not borders.leftHand(nil))

getPlayerVehicle, getAllVehicles, castRayStatic = nil, nil, nil
print('Review fixes: freight follows the road, Earth places fallback, trailer room and roofs, steady ground, bus room, deck, left-hand traffic')

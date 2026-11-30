-- Straps on towed cars (Jan, 2026-11-30: always on, break in a crash): the rules and the hold on the trailer.
local straps = require('cargoEarth/straps')
local tow = require('cargoEarth/tow')

-- rules
assert(straps.decide(0.02, 0.01, 0.8) == 'hold', 'small shift under braking is held')
assert(straps.decide(0.2, 0.01, 1.0) == 'pull', 'a slide is pulled back')
assert(straps.decide(0.02, 0.1, 1.0) == 'pull', 'a turn on the deck is pulled back')
assert(straps.decide(0.2, 0.01, 7) == 'snap', 'a crash breaks them')
assert(straps.decide(1.5, 0, 1) == 'snap', 'a hard knock breaks them')
assert(straps.decide(1.5, 0, 9, true) == 'pull', 'a hitch in the game never breaks them')

-- the trailer's change of speed: braking 1 g is not a crash, stopping from 50 km/h in 0.1 s is
local m = straps.meter()
local g
for i = 0, 20 do g = m.add(1 / 60, 20 - 9.81 * i / 60, 0) end
assert(g and math.abs(g - 1) < 0.05, 'hard braking reads 1 g: ' .. tostring(g))
m.reset()
for _ = 1, 10 do m.add(1 / 60, 14, 0) end
for i = 1, 6 do g = m.add(1 / 60, math.max(0, 14 - 14 * i / 6), 0) end
assert(g and g > straps.BREAK_G, 'a crash reads more than the limit: ' .. tostring(g))

-- damage excused does not count
assert(tow.newDamage(1500, 1000, 300, 100) == 300)
assert(tow.newDamage(1500, 1000, 900, 0) == 0)
assert(tow.newDamage(1500, nil, 0, nil) == 0)

-- the hold on a trailer (game stubs as in tests/tow-teleport.lua)
package.loaded['cargoEarth/trailers'] = nil
local trailers = require('cargoEarth/trailers')
log = log or function() end
local Vector = {}
Vector.__index = Vector
function vec3(x, y, z)
  if type(x) == 'table' then return vec3(x.x, x.y, x.z) end
  return setmetatable({ x = x, y = y, z = z }, Vector)
end
function Vector.__add(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
function Vector.__sub(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
function Vector.__mul(a, b) return vec3(a.x * b, a.y * b, a.z * b) end
function Vector:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function Vector:cross(b) return vec3(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
function Vector:length() return math.sqrt(self:dot(self)) end
function Vector:normalized() return self * (1 / self:length()) end
local rotation = { x = 0, y = 0, z = 0, w = 1 }
rotation.inversed = function() return rotation end
setmetatable(rotation, { __mul = function() return rotation end })
quatFromDir = function() return rotation end
castRayStatic = function() return nil end
local function vehicle(id)
  return {
    p = vec3(0, 0, 0), dir = vec3(0, 1, 0), v = vec3(0, 0, 0), getID = function() return id end,
    getPosition = function(self) return self.p end,
    getDirectionVector = function(self) return vec3(self.dir) end,
    getDirectionVectorUp = function() return vec3(0, 0, 1) end,
    getVelocityXYZ = function(self) return self.v.x, self.v.y, self.v.z end,
    setPosition = function(self, p) self.p = p end, queueLuaCommand = function() end,
    getRefNodeId = function() return 0 end,
    applyClusterVelocityScaleAdd = function(self, _, scale, x, y, z) self.given = vec3(x, y, z) end,
    setClusterPosRelRot = function(self, ref, x, y, z) self.p = vec3(x, y, z) end,
    delete = function() end
  }
end
local trailer, car = vehicle(1), vehicle(2)
local objects = { trailer, car }
scenetree = { findObjectById = function(id) return objects[id] end }
getPlayerVehicle = function() return nil end
core_vehicles = { spawnNewVehicle = function() return car end }
trailers.ownTowTrailer = function() return 1, 'tiltdeck' end
require('cargoEarth/earth').towWorldMoving = function() return false end
local damage = 0
map = { objects = { [2] = { damage = 0 } } }
local function setDamage(d) damage = d map.objects[2].damage = d end
local function tick(dt) trailers.update(dt or 1 / 60, dt or 1 / 60) end
assert(trailers.adopt('cartrailer'))
-- loose unless the player picks the straps when loading (Jan: experimental choice)
assert(trailers.loadTowed({ 'covet' }))
assert(trailers.strappedCount() == 0, 'loose by default')
-- a loose car still settles: its settling damage is excused too (Codex)
trailer.v = vec3(0, 20, 0)
tick()
local e0 = trailers.towExcusedDamage()
setDamage(damage + 50)
tick()
assert(trailers.towExcusedDamage() == e0 + 50, 'loose settling damage excused')
trailer.v = vec3(0, 0, 0)
trailers.setStrapping(true)
assert(trailers.loadTowed({ 'covet' }))
assert(trailers.strappedCount() == 1)
-- settling: the car may still move, and damage then is not the driver's
trailer.v = vec3(0, 20, 0)   -- already on the move (a speed jump would read as a crash)
tick()
setDamage(400)
for _ = 1, 150 do tick() end
assert(trailers.towExcusedDamage() == 400, 'settling damage excused')
-- in slow motion settling takes longer in real time, and its damage stays excused (Codex)
assert(trailers.loadTowed({ 'covet' }))
for _ = 1, 300 do trailers.update(1 / 60, 1 / 600) end   -- 5 real s at 0.1x: still settling
local before = trailers.towExcusedDamage()
setDamage(damage + 100)
trailers.update(1 / 60, 1 / 600)
assert(trailers.towExcusedDamage() == before + 100, 'slow-motion settling damage excused')
for _ = 1, 150 do tick() end
local place = car.p - trailer.p
-- driving at 20 m/s, braking: the car slides forward 30 cm and is pulled back with the trailer's speed
for _ = 1, 10 do tick() end
car.p = car.p + vec3(0, 0.3, 0)
tick()
assert((car.p - trailer.p - place):length() < 1e-6, 'pulled back into place')
assert(car.given and car.given.y == 20, 'given the trailer speed')
assert(not trailers.strapsBroke())
-- a small shift stays
car.p = car.p + vec3(0, 0.05, 0)
tick()
assert((car.p - trailer.p - place):length() > 0.04, 'slack is left alone')
-- damage from a real hit later counts
for _ = 1, 200 do tick() end
local excused = trailers.towExcusedDamage()
setDamage(900)
tick()
assert(trailers.towExcusedDamage() == excused, 'damage while driving counts')
-- a hitch in the game: damage in the next seconds is excused, and the straps hold
car.p = car.p + vec3(0, 2, 0)
tick(0.5)
assert(trailers.strappedCount() == 1 and (car.p - trailer.p - place):length() < 1e-6, 'a lag jump is pulled back, not broken')
setDamage(1300)
tick()
assert(trailers.towExcusedDamage() == excused + 400, 'damage after a hitch excused')
-- a crash: the trailer stops dead and the straps break; the car then rides loose
for _ = 1, 200 do tick() end
for i = 1, 6 do trailer.v = vec3(0, math.max(0, 20 - 20 * i / 6), 0) tick() end
assert(trailers.strapsBroke() and trailers.strappedCount() == 0, 'straps break in a crash')
assert(not trailers.strapsBroke(), 'told once')
car.p = car.p + vec3(0, 0.5, 0)
local loose = car.p
tick()
assert(car.p == loose, 'a loose car is not held')
print('Straps: hold, slack, pull back with the trailer speed, lag and settle damage excused, break in a crash')

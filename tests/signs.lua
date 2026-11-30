-- Business signs: a sign on the road-facing wall of a restaurant's building, one on posts at a filling station with
-- no building, real names in Czech letters, a plain label for names the font can't write, and signs going away.
local saved = { castRayStatic = castRayStatic, vec3 = vec3, map = map, scenetree = scenetree, createObject = createObject,
  writeFile = writeFile, FS = FS, loadJsonMaterialsFile = loadJsonMaterialsFile,
  earth = package.loaded['cargoEarth/earth'], signs = package.loaded['cargoEarth/signs'],
  place = package.loaded['cargoEarth/signplace'], mesh = package.loaded['cargoEarth/signmesh'] }

local K = 111320
local COS = math.cos(math.rad(50))
local function toXY(lat, lon) return (lon - 14) * K * COS, (lat - 50) * K end
local function toGeo(x, y) return 50 + y / K, 14 + x / (K * COS) end

-- one building, 10 x 10 m and 8 m tall, the road 6 m south of it running east-west
local B = { x0 = 0, y0 = 0, x1 = 10, y1 = 10, z1 = 8 }
vec3 = function(x, y, z) return { x = x, y = y, z = z } end
castRayStatic = function(o, d, len)
  local best = len
  if d.z < 0 then best = math.min(best, o.z / -d.z) end -- the ground at z = 0
  local tmin, tmax = 0, len
  for _, ax in ipairs({ { 'x', B.x0, B.x1 }, { 'y', B.y0, B.y1 }, { 'z', 0, B.z1 } }) do
    local k, lo, hi = ax[1], ax[2], ax[3]
    if math.abs(d[k]) < 1e-9 then
      if o[k] < lo or o[k] > hi then tmin = math.huge end
    else
      local t1, t2 = (lo - o[k]) / d[k], (hi - o[k]) / d[k]
      if t1 > t2 then t1, t2 = t2, t1 end
      tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
    end
  end
  if tmin <= tmax and tmin > 0 then best = math.min(best, tmin) end
  return best
end
map = {
  getMap = function() return { nodes = {
    a = { pos = { x = -60, y = -6, z = 0 }, radius = 3, links = { b = { drivability = 1 } } },
    b = { pos = { x = 80, y = -6, z = 0 }, radius = 3, links = { a = { drivability = 1 } } } } } end,
  findClosestRoad = function() return 'a', 'b' end,
}
local objects, files, materialsLoaded = {}, {}, false
local function newObject()
  local o = { fields = {} }
  function o:setField(k, _, v) self.fields[k] = v end
  function o:setPosition(p) self.pos = p end
  function o:registerObject(name) self.name = name objects[name] = self return true end
  function o:addObject() end
  function o:delete() if self.name then objects[self.name] = nil end self.deleted = true end
  return o
end
scenetree = { MissionGroup = newObject(), findObject = function(name)
  if name == 'cargoEarthSign_ink' then return materialsLoaded and {} or nil end
  return objects[name] end }
createObject = function() return newObject() end
loadJsonMaterialsFile = function() materialsLoaded = true end
writeFile = function(path, text) files[path] = text return true end
FS = { fileExists = function(_, p) return files[p] ~= nil end, removeFile = function(_, p) files[p] = nil end,
  directoryExists = function() return true end, directoryCreate = function() end }

local asks = 0
local blat, blon = toGeo(0, 0)
local outline = {}
for _, c in ipairs({ { 0, 0 }, { 10, 0 }, { 10, 10 }, { 0, 10 }, { 0, 0 } }) do
  local la, lo = toGeo(c[1], c[2])
  outline[#outline + 1] = { la, lo }
end
package.loaded['cargoEarth/earth'] = {
  worldXY = function(_, pt) return toXY(pt[1], pt[2]) end,
  rebasing = function() return false end,
  has = function() return true end,
  buildings = function(lat, lon, cb)
    asks = asks + 1
    cb({ buildings = { { id = 'b1', lat = blat, lon = blon, class = 'commercial', outline = outline } }, complete = true })
    return asks
  end,
}
package.loaded['cargoEarth/signs'], package.loaded['cargoEarth/signplace'], package.loaded['cargoEarth/signmesh'] = nil, nil, nil
local signs = require('cargoEarth/signs')
local mesh = require('cargoEarth/signmesh')

-- lettering: Czech letters are real glyphs, Chinese falls back to what the place is
local text, generic = mesh.text('Restaurace U Zlatého Žluťoučkého koně', 'restaurant')
assert(not generic and text:find('Žluťoučkého'), 'a Czech name is written as it is')
text, generic = mesh.text('北京饭店', 'restaurant')
assert(generic and text == 'Restaurant', 'a name in letters the sign has not falls back to the label')
local long = mesh.lettering(string.rep('Pizzerie ', 8), 'pizza')
local short = mesh.lettering('Pizza', 'pizza')
assert(long.width > short.width and mesh.widthFor(long) == mesh.MAX_WIDTH, 'a long name is cut at the widest board')
assert(signs.style('restaurant', 'grocery') == 'grocery' and signs.style('restaurant', 'pizza') == 'pizza'
  and signs.style('depot', nil, 'ce:stream:shop') == 'shop' and signs.style('depot', nil, 'logistics') == 'warehouse'
  and signs.style('depot', nil, 'sawmill') == 'factory' and signs.style('fuel') == 'fuel', 'styles by kind')

local rLat, rLon = toGeo(5, 5)       -- the restaurant inside the building
local fLat, fLon = toGeo(30, -12)    -- a filling station south of the road, no building
local places = {
  { key = 'r:1', name = 'Pizzerie Kočka', style = 'pizza', lat = rLat, lon = rLon },
  { key = 'f:1', name = 'Benzina', style = 'fuel', lat = fLat, lon = fLon },
}
local function candidates() return places end
local pLat, pLon = toGeo(5, -20)
local pose = { lat = pLat, lon = pLon, x = 5, y = -20, z = 1, anchorLat = 50, anchorLon = 14 }
local clock = 0
for _ = 1, 3 do clock = clock + 1.1 signs.tick(pose, clock, candidates) end
assert(mesh.count() == 2, 'two signs up, got ' .. mesh.count())

local wall, pole
for _, o in pairs(objects) do
  if o.fields.shapeName then
    local dae = files[o.fields.shapeName]
    assert(dae and dae:find('<COLLADA', 1, true) and dae:find('cargoEarthSign_ink', 1, true), 'a sign shape was written')
    if o.pos.y < 0 and o.pos.y > -1 then wall = o else pole = o end
  end
  assert(o.fields.collisionType == nil or o.fields.collisionType == 'None', 'signs have no collision')
end
assert(wall, 'the restaurant sign is on the building\'s south wall, facing the road')
assert(math.abs(wall.pos.z - 3.15) < 0.01 and wall.pos.x > 0.3 and wall.pos.x < 9.7, 'at shop-sign height on the wall')
assert(wall.fields.shapeName and files[wall.fields.shapeName]:find('cargoEarthSign_brick', 1, true), 'pizza: a brick board')
assert(pole and pole.pos.y < -6 - 3 - 2.4 and math.abs(pole.pos.z - 2.6) < 0.01, 'the station sign stands on posts off the road')
assert(files[pole.fields.shapeName]:find('cargoEarthSign_post', 1, true), 'with posts')
assert(asks == 2, 'each place asked once for its buildings')

-- a second tenant of the same building gets its own slot on the wall, not the same spot
places[3] = { key = 'r:2', name = 'Kavárna', style = 'cafe', lat = rLat, lon = rLon }
clock = clock + 1.1 signs.tick(pose, clock, candidates)
assert(mesh.count() == 3, 'three signs')
local spots = {}
for _, o in pairs(objects) do if o.pos and o.pos.y < 0 and o.pos.y > -1 then spots[#spots + 1] = o.pos.x end end
assert(#spots == 2 and math.abs(spots[1] - spots[2]) > 1.6, 'two signs side by side on the wall')

-- driving away takes them down and deletes their shapes
local far = { lat = pLat, lon = pLon, x = 5, y = -600, z = 1, anchorLat = 50, anchorLon = 14 }
far.lat = toGeo(5, -600)
clock = clock + 1.1 signs.tick(far, clock, candidates)
assert(mesh.count() == 0, 'no signs far away')
for _ in pairs(files) do error('the sign shapes are deleted') end

-- coming back puts them on the same stretches of wall (the wall the old signs used was given back)
local function wallSpots()
  local list = {}
  for _, o in pairs(objects) do if o.pos and o.pos.y < 0 and o.pos.y > -1 then list[#list + 1] = o.pos.x end end
  table.sort(list)
  return table.concat(list, ' ')
end
table.sort(spots)
local before = table.concat(spots, ' ')
for _ = 1, 4 do
  clock = clock + 1.1 signs.tick(pose, clock, candidates)
  assert(mesh.count() == 3 and wallSpots() == before, 'back again, same spots: ' .. wallSpots() .. ' / ' .. before)
  clock = clock + 1.1 signs.tick(far, clock, candidates)
end
clock = clock + 1.1 signs.tick(pose, clock, candidates)

-- a rebase takes them down but keeps what Earth said about the buildings
signs.clear(true)
assert(mesh.count() == 0, 'cleared')
clock = clock + 1.1 signs.tick(pose, clock, candidates)
assert(mesh.count() == 3 and asks == 3, 'placed again without asking Earth again')
signs.clear()

-- Earth's first answer has only a shed next door; the full one has the restaurant's building: the sign moves onto it
local shed = {}
for _, c in ipairs({ { 20, 20 }, { 24, 20 }, { 24, 24 }, { 20, 24 }, { 20, 20 } }) do
  local la, lo = toGeo(c[1], c[2])
  shed[#shed + 1] = { la, lo }
end
local later
package.loaded['cargoEarth/earth'].buildings = function(_, _, cb)
  cb({ buildings = { { id = 'shed', lat = blat, lon = blon, class = 'commercial', outline = shed } }, pending = true })
  later = function() cb({ buildings = { { id = 'b1', lat = blat, lon = blon, class = 'commercial', outline = outline } }, complete = true }) end
  return 1
end
places = { { key = 'r:1', name = 'Pizzerie Kočka', style = 'pizza', lat = rLat, lon = rLon } }
clock = clock + 1.1 signs.tick(pose, clock, candidates)
assert(mesh.count() == 1 and wallSpots() == '', 'on posts at first')
later()
clock = clock + 1.1 signs.tick(pose, clock, candidates)
assert(mesh.count() == 1 and wallSpots() ~= '', 'moved onto its building once the full answer came')
signs.forget()

-- answers still pending keep their request counted: never more than two asked at once
local asked = 0
package.loaded['cargoEarth/earth'].buildings = function(_, _, cb)
  asked = asked + 1
  cb({ buildings = {}, pending = true })
  return asked
end
places = {}
for i = 1, 6 do places[i] = { key = 'r:' .. i, name = 'Bistro ' .. i, style = 'restaurant', lat = rLat, lon = rLon } end
for _ = 1, 3 do clock = clock + 1.1 signs.tick(pose, clock, candidates) end
assert(asked == 2 and signs.status().asking == 2, 'two requests at once while they are pending, got ' .. asked)
clock = clock + 200 signs.tick(pose, clock, candidates)
assert(signs.status().asking <= 2, 'timed-out requests are let go')
signs.forget()

castRayStatic, vec3, map, scenetree, createObject = saved.castRayStatic, saved.vec3, saved.map, saved.scenetree, saved.createObject
writeFile, FS, loadJsonMaterialsFile = saved.writeFile, saved.FS, saved.loadJsonMaterialsFile
package.loaded['cargoEarth/earth'], package.loaded['cargoEarth/signs'] = saved.earth, saved.signs
package.loaded['cargoEarth/signplace'], package.loaded['cargoEarth/signmesh'] = saved.place, saved.mesh
print('Business signs: on the road-facing wall at 3.15 m, on posts without a building, tenants side by side, Czech names, fallback label, taken down far away and back on the same spots, moved onto the building when the full answer from Earth comes')

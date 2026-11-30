-- cargoEarth/signplace: where a business's sign goes. On the wall of its building that faces the road, at shop-sign
-- height, checked with rays against the wall BeamNG.Earth loaded; a place standing in no building (a filling station's
-- forecourt, a yard) gets a sign on two posts beside it instead, facing the road.
--
-- The wall search follows the MIT-licensed "BeamNG.Earth Business Signs" add-on
-- (github.com/wyo-backroads/Beamngearth-Business-Signs, Copyright (c) 2026 wyo-backroads, TecnaGamer).
local M = {}

local EDGE_CLEARANCE = 0.35
local TENANT_GAP = 0.35
M.MIN_WIDTH = 1.65
local WALL_TOLERANCE = 1.25
local PANEL_FLATNESS = 0.018
M.PANEL_HEIGHT = 0.75
local WALL_START = 3.5
M.HOST_M = 12          -- a place this close to a footprint belongs to that building (Overture points are approximate)
M.POLE_Z = 2.6         -- a sign on posts: its middle this high over the ground
M.MAX_PROBES = 54      -- rays one place may cast

local excluded = {
  bridge_pier = true, bridge_structure = true, carport = true, garage = true, garages = true,
  parking = true, roof = true, shed = true, ship = true, shelter = true, silo = true, storage_tank = true,
}

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end
local function clamp(n, lo, hi) return math.max(lo, math.min(n, hi)) end
local function squared(x, y) return x * x + y * y end

-- A building row ({ id, class, outline = { {lat, lon}... } }) in game coordinates, counter-clockwise, or nil.
function M.footprint(row, toGame)
  if type(row) ~= 'table' or type(row.outline) ~= 'table' or excluded[row.class] then return nil end
  local points = {}
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(row.outline) do
    local lat, lon = type(p) == 'table' and p[1], type(p) == 'table' and p[2]
    if not (finite(lat) and finite(lon)) then return nil end
    local x, y = toGame(lat, lon)
    if not (finite(x) and finite(y)) then return nil end
    local prev = points[#points]
    if not prev or squared(x - prev.x, y - prev.y) > 0.0001 then
      points[#points + 1] = { x = x, y = y }
      minX, minY = math.min(minX, x), math.min(minY, y)
      maxX, maxY = math.max(maxX, x), math.max(maxY, y)
    end
  end
  local first, last = points[1], points[#points]
  if #points > 1 and squared(first.x - last.x, first.y - last.y) <= 0.0001 then points[#points] = nil end
  if #points < 3 then return nil end
  local twiceArea = 0
  local a = points[#points]
  for _, b in ipairs(points) do
    twiceArea = twiceArea + (a.x - minX) * (b.y - minY) - (b.x - minX) * (a.y - minY)
    a = b
  end
  if math.abs(twiceArea) < 8 then return nil end
  if twiceArea < 0 then
    for i = 1, math.floor(#points / 2) do
      local j = #points + 1 - i
      points[i], points[j] = points[j], points[i]
    end
  end
  return { id = tostring(row.id), area = math.abs(twiceArea) / 2, points = points,
    minX = minX, minY = minY, maxX = maxX, maxY = maxY }
end

function M.contains(b, x, y)
  if x < b.minX or x > b.maxX or y < b.minY or y > b.maxY then return false end
  local inside = false
  local points = b.points
  local a = points[#points]
  for _, p in ipairs(points) do
    if (a.y > y) ~= (p.y > y) and x < a.x + (p.x - a.x) * (y - a.y) / (p.y - a.y) then inside = not inside end
    a = p
  end
  return inside
end

-- How far (x, y) is from the footprint's outline, 0 inside.
function M.distance(b, x, y)
  if M.contains(b, x, y) then return 0 end
  local best = math.huge
  local points = b.points
  for i, a in ipairs(points) do
    local p = points[i % #points + 1]
    local dx, dy = p.x - a.x, p.y - a.y
    local len2 = squared(dx, dy)
    local t = len2 > 0 and clamp(((x - a.x) * dx + (y - a.y) * dy) / len2, 0, 1) or 0
    best = math.min(best, math.sqrt(squared(a.x + t * dx - x, a.y + t * dy - y)))
  end
  return best
end

-- The building a place belongs to: the smallest footprint it stands in, else the nearest within HOST_M.
function M.host(buildings, x, y)
  local host, hostD
  for _, b in ipairs(buildings) do
    local d = M.distance(b, x, y)
    if d <= M.HOST_M and (not host or d < hostD or (d == hostD and (b.area < host.area
        or (b.area == host.area and b.id < host.id)))) then host, hostD = b, d end
  end
  return host
end

-- The road nearest a point: score (lower is a better wall to face it), the road's height, and the road point.
local function closestRoad(nodes, x, y, z, nx, ny, wall)
  if not (nodes and map and map.findClosestRoad) then return end
  local n1, n2 = map.findClosestRoad(vec3(x + (nx or 0) * 1.5, y + (ny or 0) * 1.5, z))
  local a, b = nodes[n1], nodes[n2]
  if not (a and b and a.pos and b.pos and finite(a.pos.z) and finite(b.pos.z)) then return end
  local link = (a.links and a.links[n2]) or (b.links and b.links[n1])
  if not link or (finite(link.drivability) and link.drivability <= 0) then return end
  local dx, dy = b.pos.x - a.pos.x, b.pos.y - a.pos.y
  local length2 = squared(dx, dy)
  if length2 < 0.01 then return end
  local t = clamp(((x - a.pos.x) * dx + (y - a.pos.y) * dy) / length2, 0, 1)
  local rx, ry = a.pos.x + t * dx - x, a.pos.y + t * dy - y
  local distance = math.sqrt(squared(rx, ry))
  local roadZ = a.pos.z + t * (b.pos.z - a.pos.z)
  if not finite(roadZ) or math.abs(z - roadZ) > 35 then return end
  local road = { x = x + rx, y = y + ry, z = roadZ, distance = distance,
    width = finite(a.radius) and a.radius or 3 }
  if not wall then return distance, roadZ, road end
  if distance > 42 or rx * wall.nx + ry * wall.ny < math.max(0.25, distance * 0.22) then return end
  local tangent = math.abs((dx * wall.dx + dy * wall.dy) / math.sqrt(length2))
  return distance + 4 * (1 - tangent), roadZ, road
end
M.closestRoad = closestRoad

local function facades(building, x0, y0, nodes, z)
  local walls, points = {}, building.points
  for i, a in ipairs(points) do
    local b = points[i % #points + 1]
    local length = math.sqrt(squared(b.x - a.x, b.y - a.y))
    if length >= M.MIN_WIDTH + 2 * EDGE_CLEARANCE then
      local dx, dy = (b.x - a.x) / length, (b.y - a.y) / length
      local along = clamp((x0 - a.x) * dx + (y0 - a.y) * dy, 0, length)
      local x, y = a.x + along * dx, a.y + along * dy
      local wall = { index = i, a = a, dx = dx, dy = dy, nx = dy, ny = -dx, length = length, along = along }
      local road, roadZ = closestRoad(nodes, x, y, z, wall.nx, wall.ny, wall)
      wall.score = (road or 50) + 0.7 * math.sqrt(squared(x0 - x, y0 - y))
      wall.roadZ = roadZ
      walls[#walls + 1] = wall
    end
  end
  table.sort(walls, function(a, b)
    if a.score == b.score then return a.index < b.index end
    return a.score < b.score
  end)
  return walls
end

local function freeSlots(occupied, wall, desiredWidth)
  local candidates = {}
  local start = EDGE_CLEARANCE
  local function consider(last)
    local width = math.min(desiredWidth, last - start)
    if width >= M.MIN_WIDTH then
      local center = clamp(wall.along, start + width / 2, last - width / 2)
      candidates[#candidates + 1] = { center = center, width = width }
    end
  end
  for _, slot in ipairs(occupied) do
    consider(slot.first - TENANT_GAP)
    start = slot.last + TENANT_GAP
  end
  consider(wall.length - EDGE_CLEARANCE)
  table.sort(candidates, function(a, b) return math.abs(a.center - wall.along) < math.abs(b.center - wall.along) end)
  return candidates
end

local function clearApproach(buildings, host, wall, x, y, width)
  for _, position in ipairs({ -width / 2, 0, width / 2 }) do
    for _, out in ipairs({ 0.22, 1.4, WALL_START }) do
      local px, py = x + wall.dx * position + wall.nx * out, y + wall.dy * position + wall.ny * out
      for _, other in ipairs(buildings) do
        if (other ~= host or out > 0.22) and M.contains(other, px, py) then return false end
      end
    end
  end
  return true
end

local function confirmWall(ray, wall, x, y, z, width)
  local function hit(along, up)
    local dist = ray(x + wall.dx * along + WALL_START * wall.nx, y + wall.dy * along + WALL_START * wall.ny, z + up,
      -wall.nx, -wall.ny, 0, WALL_START + WALL_TOLERANCE + 0.01)
    if dist and math.abs(WALL_START - dist) <= WALL_TOLERANCE then return WALL_START - dist end
  end
  local half = width / 2
  local center = hit(0, 0)
  if not center then return end
  local left, right = hit(-half, 0), hit(half, 0)
  if not (left and right) then return end
  local middle = (left + right) / 2
  local slope = (right - left) / width
  if math.abs(center - middle) > PANEL_FLATNESS or math.abs(slope) > 0.18 then return end
  local outside = math.max(center - middle, 0)
  -- the hits have to agree over the whole board: a fence, an open door or an overhang often hits only one row
  for _, up in ipairs({ -M.PANEL_HEIGHT / 2, M.PANEL_HEIGHT / 2 }) do
    for _, along in ipairs({ -half, 0, half }) do
      local measured = hit(along, up)
      local expected = middle + along * slope
      if not measured or math.abs(measured - expected) > PANEL_FLATNESS then return end
      outside = math.max(outside, measured - expected)
    end
  end
  local norm = math.sqrt(1 + slope * slope)
  local dx, dy = (wall.dx + slope * wall.nx) / norm, (wall.dy + slope * wall.ny) / norm
  local seat = middle + outside + 0.008
  return x + wall.nx * seat, y + wall.ny * seat, dx, dy
end

local function groundAt(ray, x, y, reference)
  local high = reference + 38
  local d = ray(x, y, high, 0, 0, -1, 93)
  return d and high - d or nil
end

local function onWall(ray, host, buildings, wall, slot, z)
  local x = wall.a.x + wall.dx * slot.center
  local y = wall.a.y + wall.dy * slot.center
  if not clearApproach(buildings, host, wall, x, y, slot.width) then return end
  local ground = groundAt(ray, x + wall.nx * 2.25, y + wall.ny * 2.25, wall.roadZ or z)
  if not ground then return end
  if wall.roadZ and (ground > wall.roadZ + 6 or ground < wall.roadZ - 8) then return end
  for _, above in ipairs({ 3.15, 2.55 }) do
    local height = ground + above
    local sx, sy, dx, dy = confirmWall(ray, wall, x, y, height, slot.width)
    if sx then return { x = sx, y = sy, z = height, dx = dx, dy = dy, width = slot.width } end
  end
end

-- Give a sign's stretch of wall back (the sign went away or could not be shown).
function M.release(sign)
  local t = sign and sign.taken
  if not t then return end
  sign.taken = nil
  for i, slot in ipairs(t.list) do
    if slot == t.slot then table.remove(t.list, i) return end
  end
end

-- A sign for one place.
--   place: { x, y (game), width (wanted, m) }; buildings: footprints round it (M.footprint), with taken slots kept on
--   them between calls (b.slots); ctx: { ray = castRay(x, y, z, dx, dy, dz, reach) -> distance, nodes = road graph
--   nodes, z = a height near by, from = { x, y } where the player is }.
-- Returns sign { x, y, z, dx, dy, width, pole }, or nil and 'later' (the walls or the ground are not loaded yet) or
-- 'none' (no place for a sign).
function M.place(place, buildings, ctx)
  local ray, nodes, z = ctx.ray, ctx.nodes, ctx.z
  local host = M.host(buildings, place.x, place.y)
  if host then
    host.slots = host.slots or {}
    local probed = false
    for _, wall in ipairs(facades(host, place.x, place.y, nodes, z)) do
      local slots = host.slots[wall.index] or {}
      for _, slot in ipairs(freeSlots(slots, wall, place.width)) do
        probed = true
        local sign = onWall(ray, host, buildings, wall, slot, z)
        if sign then
          local taken = { first = slot.center - slot.width / 2, last = slot.center + slot.width / 2 }
          slots[#slots + 1] = taken
          table.sort(slots, function(a, b) return a.first < b.first end)
          host.slots[wall.index] = slots
          sign.taken = { list = slots, slot = taken } -- give back with M.release when the sign goes
          return sign
        end
        if ctx.out() then return nil, 'later' end
      end
    end
    -- walls there but none confirmed: the building's collision is not loaded yet, or every wall is taken / blocked
    if probed then return nil, 'later' end
    return nil, 'none'
  end
  -- no building: on posts beside the point, the board's face to the road (or to the player)
  local road = select(3, closestRoad(nodes, place.x, place.y, z))
  local fx, fy
  if road and road.distance > 0.5 and road.distance < 60 then fx, fy = road.x - place.x, road.y - place.y
  elseif ctx.from then fx, fy = ctx.from.x - place.x, ctx.from.y - place.y end
  if not fx then return nil, 'none' end
  local len = math.sqrt(squared(fx, fy))
  if len < 0.01 then return nil, 'none' end
  local nx, ny = fx / len, fy / len
  local x, y = place.x, place.y
  -- keep off the carriageway: at least 2.5 m past its edge
  if road and road.distance < 60 then
    local keep = (road.width or 3) + 2.5
    if road.distance < keep then x, y = road.x - nx * keep, road.y - ny * keep end
  end
  for _, b in ipairs(buildings) do
    if M.contains(b, x, y) then return nil, 'none' end
  end
  local ground = groundAt(ray, x, y, road and road.z or z)
  if not ground then return nil, 'later' end
  local width = math.min(place.width, 4.5)
  -- the tangent points right as seen from the road: normal (nx, ny) = (dy, -dx)
  return { x = x, y = y, z = ground + M.POLE_Z, dx = -ny, dy = nx, width = width, pole = M.POLE_Z }
end

return M

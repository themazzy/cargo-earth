-- cargoEarth/signs: a sign with the name and a small icon on the businesses the mod knows (restaurants and grocers,
-- workplaces, filling stations and chargers, car parts shops and workshops), only near the player.
--
-- Each place asks BeamNG.Earth once for the building footprints round it (kept in lat / lon, so a rebase does not
-- lose them); the sign goes on the wall facing the road once Earth has loaded that wall (signplace), as its own small
-- mesh (signmesh). Signs come within NEAR_M and go past KEEP_M; at most MAX_SIGNS at once.
local M = {}

local earth = require('cargoEarth/earth')
local place = require('cargoEarth/signplace')
local mesh = require('cargoEarth/signmesh')

M.NEAR_M = 250          -- signs appear this close (building walls load round 300 m)
M.KEEP_M = 330          -- and go further away than this
M.MAX_SIGNS = 30
M.MAX_ASKING = 2        -- building requests to BeamNG.Earth at once
M.ASK_TIMEOUT = 160     -- s (Earth gives up on a request after 150 s)
M.ASK_RETRY = 60        -- s before asking again after an error
M.RETRY_S = 4           -- a place whose wall was not loaded yet is tried again after this
M.TRIES = 8             -- and given up after this many tries (until the signs are cleared)
M.TICK_S = 1
M.RAYS_PER_TICK = 160
M.ROWS_M = 60           -- footprints kept round each place

local S = { buildings = {}, places = {}, footprints = {}, asking = 0, nextTick = 0, anchor = nil, lastError = nil }

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end

-- The sign's look for a place the mod knows: food (cat: pizza, burger, asian, kebab, cafe, czech, grocery...),
-- fuel / electric / parts / garage, or a workplace's freight type.
function M.style(kind, cat, depotType)
  if kind == 'restaurant' then
    if cat == 'grocery' then return 'grocery' end
    if mesh.STYLES[cat] and cat ~= 'shop' then return cat end
    return 'restaurant'
  end
  if kind == 'fuel' or kind == 'electric' or kind == 'parts' or kind == 'garage' then return kind end
  if kind == 'depot' then
    local t = tostring(depotType or '')
    if t:find('shop', 1, true) then return 'shop' end
    if t:find('yard', 1, true) or t == 'logistics' or t == 'port' or t == 'rail_terminal' or t == 'fuel_depot' then
      return 'warehouse'
    end
    return 'factory'
  end
  return 'shop'
end

local function metresApart(lat1, lon1, lat2, lon2)
  local k = 111320
  local dx = (lon2 - lon1) * k * math.cos(math.rad((lat1 + lat2) / 2))
  return math.sqrt(dx * dx + ((lat2 - lat1) * k) ^ 2)
end

-- Take the signs down. keepBuildings: the footprints asked for stay known (a rebase or a teleport).
function M.clear(keepBuildings)
  mesh.clear()
  S.places, S.footprints = {}, {}
  if not keepBuildings then S.buildings = {} S.asking = 0 end
end

-- The level went away with its objects.
function M.forget()
  mesh.forget()
  S.places, S.footprints, S.buildings, S.asking, S.anchor = {}, {}, {}, 0, nil
end

-- Take one sign down and give its wall back.
local function hide(key)
  local state = S.places[key]
  if state and state.sign then place.release(state.sign) end
  mesh.hide(key)
  S.places[key] = nil
end

local function ask(key, p, now)
  -- open: Earth still owes an answer (also after a first answer that said more is coming); counted in S.asking
  local entry = { status = 'asking', at = now, open = true }
  S.buildings[key] = entry
  S.asking = S.asking + 1
  local function close()
    if entry.open then entry.open = false S.asking = math.max(0, S.asking - 1) end
  end
  entry.close = close
  local buildings = earth.buildings or function() return nil, 'BeamNG.Earth without building data' end
  local id, why = buildings(p.lat, p.lon, function(result)
    if S.buildings[key] ~= entry then return end
    if not (type(result) == 'table' and result.pending and not result.error) then close() end
    if type(result) ~= 'table' or result.error then
      entry.status, entry.at = 'failed', now
      S.lastError = result and result.error
      return
    end
    local rows = {}
    for _, b in ipairs(type(result.buildings) == 'table' and result.buildings or {}) do
      if type(b) == 'table' and finite(b.lat) and finite(b.lon) and metresApart(p.lat, p.lon, b.lat, b.lon) <= M.ROWS_M then
        rows[#rows + 1] = b
      end
    end
    -- the first answer comes from the cells on disk; wait for the full one unless it already has the place's building
    if result.pending and #rows == 0 then entry.status = 'waiting' return end
    entry.rows, entry.status = rows, 'ready'
    hide(key) -- placed again with what came (a later answer can have the building an earlier one had not)
  end)
  if not id then
    close()
    -- no building data in this BeamNG.Earth: every sign stands on posts
    entry.status, entry.rows = (why == 'BeamNG.Earth without building data') and 'ready' or 'failed', {}
    if entry.status == 'failed' then S.lastError = why end
  end
end

local function footprintsFor(entry, toGame)
  local list = {}
  for _, row in ipairs(entry.rows or {}) do
    local id = tostring(row.id)
    local fp = S.footprints[id]
    if fp == nil then
      fp = place.footprint(row, toGame) or false
      S.footprints[id] = fp
    end
    if fp then list[#list + 1] = fp end
  end
  return list
end

-- Every second: candidates(lat, lon, metres) -> { { key, name, style, lat, lon }, ... } of the places near by.
function M.tick(pose, now, candidates)
  if now < S.nextTick then return end
  S.nextTick = now + M.TICK_S
  if not (pose and finite(pose.x) and finite(pose.y) and finite(pose.z)) or (earth.rebasing and earth.rebasing()) then return end
  local anchor = tostring(pose.anchorLat) .. ',' .. tostring(pose.anchorLon)
  if S.anchor ~= anchor then
    if S.anchor then M.clear(true) end
    S.anchor = anchor
  end
  -- requests Earth never answered
  for key, entry in pairs(S.buildings) do
    if entry.open and now - entry.at > M.ASK_TIMEOUT then
      entry.close()
      if entry.status ~= 'ready' then entry.status, entry.at = 'failed', now end
    elseif entry.status == 'failed' and now - entry.at > M.ASK_RETRY then
      S.buildings[key] = nil
    end
  end
  local function toGame(lat, lon) return earth.worldXY(pose, { lat, lon }) end
  local list = candidates(pose.lat, pose.lon, M.KEEP_M) or {}
  local near = {}
  for _, p in ipairs(list) do
    if p.key and finite(p.lat) and finite(p.lon) and type(p.name) == 'string' then
      local x, y = toGame(p.lat, p.lon)
      if finite(x) and finite(y) then
        p.x, p.y = x, y
        p.d = math.sqrt((x - pose.x) ^ 2 + (y - pose.y) ^ 2)
        if p.d <= M.KEEP_M then near[p.key] = p end
      end
    end
  end
  -- signs that are now too far, or whose place is gone
  for _, key in ipairs(mesh.keys()) do
    if not near[key] then hide(key) end
  end
  local order = {}
  for _, p in pairs(near) do if p.d <= M.NEAR_M then order[#order + 1] = p end end
  table.sort(order, function(a, b) if a.d == b.d then return a.key < b.key end return a.d < b.d end)
  local rays, outOfRays = 0, false
  local function ray(x, y, z, dx, dy, dz, reach)
    if rays >= M.RAYS_PER_TICK or not castRayStatic then outOfRays = true return nil end
    rays = rays + 1
    local d = castRayStatic(vec3(x, y, z), vec3(dx, dy, dz), reach)
    if finite(d) and d > 0.001 and d < reach then return d end
  end
  local graph = map and type(map.getMap) == 'function' and map.getMap()
  local ctx = { ray = ray, nodes = graph and graph.nodes, z = pose.z, from = { x = pose.x, y = pose.y },
    out = function() return outOfRays end }
  local count = mesh.count()
  for _, p in ipairs(order) do
    if count >= M.MAX_SIGNS or outOfRays then break end
    local state = S.places[p.key]
    if not mesh.has(p.key) and not (state and (state.none or now < (state.retryAt or 0))) then
      local entry = S.buildings[p.key]
      if not entry then
        if S.asking < M.MAX_ASKING then ask(p.key, p, now) entry = S.buildings[p.key] end
      end
      if entry and entry.status == 'ready' then
        local text, generic = mesh.text(p.name, p.style)
        local lettering = mesh.lettering(text, (mesh.STYLES[p.style] or mesh.STYLES.shop)[2])
        local want = { x = p.x, y = p.y, width = mesh.widthFor(lettering) }
        local sign, why = place.place(want, footprintsFor(entry, toGame), ctx)
        if sign then
          sign.style = p.style
          local ok, err = mesh.show(p.key, sign, lettering)
          if ok then count = count + 1 S.places[p.key] = { generic = generic, sign = sign }
          else
            place.release(sign)
            S.lastError = err
            S.places[p.key] = { retryAt = now + M.RETRY_S * 5 }
          end
        else
          local tries = (state and state.tries or 0) + 1
          S.places[p.key] = { none = why == 'none' or tries >= M.TRIES, tries = tries, retryAt = now + M.RETRY_S }
        end
      end
    end
  end
end

-- For the settings page and debugging: how many signs are up, places near, and the last problem.
function M.status()
  local asked = 0
  for _ in pairs(S.buildings) do asked = asked + 1 end
  return { shown = mesh.count(), asked = asked, asking = S.asking, error = S.lastError,
    buildings = earth.has ~= nil and earth.has('buildings') or false }
end

return M

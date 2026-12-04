-- cargoEarth/taxifar: far destinations for long taxi rides (a player in India asked for rides between states). The
-- nearby helper areas reach only about 10 km, so when the taxi's longest ride goes past FROM_KM, this picks real towns
-- in that ring (data/cities.json, 5,000 people or more, as long-distance freight and coaches) and asks the helper for
-- each town's station (/v1/stations, Overture places, worldwide): people take a taxi to the bus or railway station of a
-- far town, or to its centre where none is mapped (villages; also with a helper from before stations). Pure rules plus a tick that is handed the helper call, so it runs without the game.
local jobs = require('cargoEarth/jobs')
local longhaul = require('cargoEarth/longhaul')
local coach = require('cargoEarth/coach')

local M = {}
M.FROM_KM = 25           -- a longest ride (road km) past this asks for far towns; shorter rides stay in the loaded areas
M.TOWNS = 8              -- far towns asked for at once
M.MOVE_KM = 40           -- pick the towns again after moving this far
M.TOWN_KM = 6            -- a town's station is this close to the town's point
M.LOADING_S, M.FAILED_S, M.LOST_S, M.IN_FLIGHT = 4, 300, 60, 2

local function finite(x) return type(x) == 'number' and x == x and x ~= math.huge and x ~= -math.huge end

-- Does this range want far towns?
function M.wanted(range)
  return type(range) == 'table' and finite(range.maxKm) and range.maxKm > M.FROM_KM
end

-- One step, from the helper tick. st: this module's state (kept by the caller). p: the player { lat, lon }. range:
-- the taxi job settings { minKm, maxKm } (road km). cities: longhaul.cities(). ask(path, onDone): the helper call.
function M.tick(st, now, p, range, cities, ask)
  if not (p and finite(p.lat) and finite(p.lon) and M.wanted(range)) then return end
  local lo = math.max(M.FROM_KM, range.minKm or 0)
  local ringKey = string.format('%d-%d', math.floor(lo), math.floor(range.maxKm))
  if st.ring ~= ringKey or not st.at or jobs.km(st.at.lat, st.at.lon, p.lat, p.lon) > M.MOVE_KM then
    st.ring, st.at, st.towns = ringKey, { lat = p.lat, lon = p.lon }, {}
    for _, c in ipairs(longhaul.pick(cities, p.lat, p.lon, lo, range.maxKm, M.TOWNS)) do
      st.towns[#st.towns + 1] = { city = c, nextAt = 0 }
    end
  end
  -- a helper from before stations: the towns are still picked again on moving, only their centres are used
  if st.old then return end
  st.pending = st.pending or {}
  local flying = 0
  for path, at in pairs(st.pending) do
    if now - at > M.LOST_S then st.pending[path] = nil else flying = flying + 1 end
  end
  for _, w in ipairs(st.towns) do
    if flying >= M.IN_FLIGHT then break end
    local path = string.format('/v1/stations?lat=%.4f&lon=%.4f', w.city.lat, w.city.lon)
    if not w.done and not st.pending[path] and now >= (w.nextAt or 0) then
      st.pending[path], flying = now, flying + 1
      ask(path, function(data, err)
        st.pending[path] = nil
        if not M.scheduled(st, w) then return end   -- picked again meanwhile
        if type(data) ~= 'table' then
          if tostring(err):find('HTTP 404', 1, true) then st.old = true end    -- a helper from before coach rides (0.10.4)
          w.nextAt, w.failed = now + M.FAILED_S, true
          return
        end
        if data.state == 'ready' then
          w.done, w.failed = true, nil
          w.station = coach.best(coach.rows(data), w.city.lat, w.city.lon, M.TOWN_KM)
        elseif data.state == 'failed' then w.nextAt, w.failed = now + M.FAILED_S, true
        else w.nextAt = now + M.LOADING_S end
      end)
    end
  end
end

function M.scheduled(st, w)
  for _, t in ipairs(st.towns or {}) do if t == w then return true end end
  return false
end

-- Where a ride to a town goes: its station, else (looked up and none, or an old helper) the town's centre.
local function target(st, t)
  if t.station then return t.station end
  if t.done or st.old then
    return { id = string.format('town:%s:%.3f,%.3f', t.city.cc or '', t.city.lat, t.city.lon), n = t.city.n,
      g = { t.city.lat, t.city.lon } }
  end
end

-- The far places found so far that lie between a and b straight km from (lat, lon), as taxi destinations
-- { id, n, town, g, far = true }. Two towns that share a station give it once.
function M.places(st, lat, lon, a, b)
  local out, seen = {}, {}
  for _, t in ipairs(st and st.towns or {}) do
    local s = target(st, t)
    if s and not seen[s.id] then
      seen[s.id] = true
      local k = jobs.km(lat, lon, s.g[1], s.g[2])
      if k >= (a or 0) and k <= (b or math.huge) then
        out[#out + 1] = { id = 'farstation:' .. s.id, n = s.n, town = t.city.n, g = { s.g[1], s.g[2] }, far = true }
      end
    end
  end
  return out
end

-- For the phone: { towns, ready, old }.
function M.status(st)
  local out = { towns = 0, ready = 0, old = st and st.old or nil }
  for _, t in ipairs(st and st.towns or {}) do
    out.towns = out.towns + 1
    if target(st, t) then out.ready = out.ready + 1 end
  end
  return out
end

return M

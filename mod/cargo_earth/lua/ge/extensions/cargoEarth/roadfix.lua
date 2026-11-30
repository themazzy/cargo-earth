-- cargoEarth/roadfix: freight jobs are priced and timed from the straight line times jobs.ROAD_FACTOR (1.3), which fits
-- Czechia but not a fjord, a lake with one bridge or a mountain pass (Jan's review, 2026-11-30). Once BeamNG.Earth's GPS
-- has planned the road for a leg, the job follows it, once per leg and only ever upwards:
--   to the pickup:   more minutes (that leg is not paid)
--   to the delivery: more minutes and more pay, the distance part growing with the road (at most MAX_PAY_FACTOR)
-- A road MUCH longer than planned (FREE_CANCEL_FACTOR) may be cancelled without a fee.
-- Pure rules: no game calls here.
local M = {}
M.TOLERANCE = 1.15         -- a road up to this much longer than planned changes nothing
M.MAX_PAY_FACTOR = 2       -- pay grows with the road up to twice the planned distance
M.FREE_CANCEL_FACTOR = 2.5 -- a road this much longer than planned can be cancelled free
M.DEFAULT_KMH = 50

local function finite(x) return type(x) == 'number' and x == x and x ~= math.huge and x ~= -math.huge end

-- Does this job get its road checked? Freight hauls (company, own trailer, tanker, long haul), not parcel rounds (their
-- stops are close together and already timed per stop), food, taxi, tow, parts or buses (those use the road already).
function M.applies(job)
  return type(job) == 'table' and type(job.haul) == 'table' and not job.route and not job.bus and not job.tow
    and not job.taxi and job.kind ~= 'food' and not job.partsRun
end

-- leg: 'pickup' or 'delivery'; roadKm: the GPS road left to that leg's stop; doneKm: straight km already covered on
-- this leg (the road is asked a moment after the leg starts); kmh: the vehicle class's planning speed.
-- Returns nil when nothing changed, else { minutes = added, pay = added, factor, freeCancel }.
function M.apply(job, leg, roadKm, doneKm, kmh)
  if not M.applies(job) or not finite(roadKm) or roadKm <= 0 then return nil end
  job.roadFix = type(job.roadFix) == 'table' and job.roadFix or {}
  if job.roadFix[leg] then return nil end
  local planned = leg == 'pickup' and (tonumber(job.pickupKm) or 0) * 1.3 or tonumber(job.km) or 0
  if not finite(planned) or planned <= 0.5 then job.roadFix[leg] = true return nil end
  local road = roadKm + math.max(0, tonumber(doneKm) or 0)
  job.roadFix[leg] = true
  local factor = road / planned
  if factor <= M.TOLERANCE then return nil end
  local out = { factor = factor, minutes = 0, pay = 0 }
  local extraKm = road - planned
  out.minutes = math.ceil(extraKm / (kmh or M.DEFAULT_KMH) * 60)
  job.minutes = (tonumber(job.minutes) or 0) + out.minutes
  if leg == 'delivery' then
    job.plannedKm = job.plannedKm or planned
    job.km = road
    -- company work pays wages from the shift's own terms: only its time follows the road
    if not job.companyShift and finite(job.pay) and job.pay > 0 then
      local paidKm = math.min(road, planned * M.MAX_PAY_FACTOR)
      -- the distance part of the pay grows in proportion (the fixed part stays): about 80 % of a freight price is km
      local add = math.floor(job.pay * 0.8 * (paidKm - planned) / planned / 5 + 0.5) * 5
      if add > 0 then job.pay, out.pay = job.pay + add, add end
    end
  end
  if factor >= M.FREE_CANCEL_FACTOR then job.freeCancel, out.freeCancel = true, true end
  return out
end

-- The line for the player.
function M.say(leg, res, roadKm)
  if not res then return nil end
  local parts = { string.format('The road is %.0f km, longer than planned.', roadKm) }
  if res.minutes > 0 then parts[#parts + 1] = string.format('+%d min', res.minutes) end
  if res.pay > 0 then parts[#parts + 1] = string.format('+%d CZK', res.pay) end
  local line = parts[1] .. (#parts > 1 and (' ' .. table.concat(parts, ', ', 2) .. '.') or '')
  if res.freeCancel then line = line .. ' You can cancel this job for free.' end
  return line
end

return M

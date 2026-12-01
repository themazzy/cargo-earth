-- Car upkeep: oil, tyres and brakes wear with the kilometres a car drives (you, or a hired driver in it) and are
-- serviced at the firm's headquarters (its workshop takes a share off) or at any fuel station. Skipped service makes a
-- breakdown more likely: the more overdue, the likelier per kilometre. Pure rules: no game calls here.
local economy = require('cargoEarth/economy')
local garage = require('cargoEarth/garage')
local faults = require('cargoEarth/faults')
local M = {}

-- every: km between services (game distances: a long evening of driving is a few hundred km); cost in CZK for a car
-- (halved 2026-11-12: a used car often needs all three at once, which cost over two hours of deliveries)
M.ITEMS = {
  { id = 'oil', name = 'Oil change', every = 800, cost = 60,
    breakdown = 'The engine runs hot and rough on the old oil: less power, and it can stall. Keep driving and it can seize.' },
  { id = 'tyres', name = 'Tyres', every = 2500, cost = 300,
    breakdown = 'A worn tyre burst: the car pulls to that side.' },
  { id = 'brakes', name = 'Brakes', every = 1600, cost = 175,
    breakdown = 'A worn brake failed on one wheel: the car pulls when you brake.' },
}
M.TIER_COST = { car = 1, suv = 1.15, van = 1.3, rigid = 2.4, semi = 3.2,  -- bigger vehicles cost more to service
  -- your own trailers (cargoEarth/trailerpool): tyres and brakes only, by size
  trailer_s = 0.4, trailer_m = 1.2, trailer_l = 1.8 }
M.SOON = 0.85            -- a service shows as soon due from this share of its interval
M.PER_KM = 0.004         -- breakdown chance per km for each whole interval overdue (half overdue: 0.2 % per km)
M.MAX_CHANCE = 0.5
M.ROADSIDE = 2           -- a breakdown's roadside help costs this many services of the failed item
M.ROADSIDE_FEE = 75
-- Breakdowns (Jan, 2026-11-30: realistic, by what was skipped; before, every breakdown kept the engine off):
--   tyres:  one tyre goes flat (the game's own deflation), the car still drives;
--   brakes: one wheel's brake almost stops working (BRAKE_LEFT of its torque), so the car pulls when braking;
--   oil:    the engine runs hot and rough (part integrity OIL_ENGINE: misfires, less power) and stalls now and then
--           (STALL_PER_KM, it starts again); every further km is another roll at the breakdown chance, and when it
--           hits the engine seizes: only then does it stay off until roadside help comes.
-- Roadside help, or a service of that item at a station or the headquarters, puts it right.
M.BRAKE_LEFT = 0.1
M.OIL_ENGINE = 0.45
M.STALL_PER_KM = 0.08
M.SEIZED = 'The engine seized: the oil change was long overdue. It will not start until roadside help comes.'
M.STARTER_WEAR = { oil = 0.6, tyres = 0.5, brakes = 0.4 }   -- a beat-up starter car starts with this much used

local byId = {}
for _, it in ipairs(M.ITEMS) do byId[it.id] = it end
M.byId = byId
-- A trailer has no engine: no oil change.
local TRAILER_ITEMS = {}
for _, it in ipairs(M.ITEMS) do if it.id ~= 'oil' then TRAILER_ITEMS[#TRAILER_ITEMS + 1] = it end end
local function items(car) return (type(car) == 'table' and car.isTrailer) and TRAILER_ITEMS or M.ITEMS end
M.items = items

local function round5(x) return math.floor(x / 5 + 0.5) * 5 end

-- The vehicle class by model: car, van, rigid (box truck) or semi (tractor).
function M.tier(car)
  -- the kind seen while the player drove it (cargoEarth/haul carrier: a tractor by its fifth wheel, an SUV by its body)
  if type(car) == 'table' and M.TIER_COST[car.vclass] then return car.vclass end
  local model = type(car) == 'table' and car.model or car
  if model == 'van' then return 'van' end
  if model == 'md_series' or model == 'midtruck' then return 'rigid' end
  if model == 'us_semi' then return 'semi' end
  if model == 'pickup' or model == 'roamer' or model == 'hopper' then return 'suv' end
  return 'car'
end

-- km since each service, created on first use. A starter car comes worn, a used car as worn as its condition.
function M.ensure(car)
  if type(car.service) ~= 'table' then
    car.service = {}
    local used = math.max(0, math.min(0.9, 1 - (tonumber(car.condition) or 1)))
    for _, it in ipairs(items(car)) do
      car.service[it.id] = (car.starter and M.STARTER_WEAR[it.id] or used) * it.every
    end
  end
  for _, it in ipairs(items(car)) do
    local v = tonumber(car.service[it.id])
    car.service[it.id] = (v and v == v and v >= 0) and v or 0
  end
  return car.service
end

-- factor: how hard the car is driven (a careless hired driver wears it faster).
function M.wear(car, km, factor)
  if not car or not km or km <= 0 then return end
  local s = M.ensure(car)
  for _, it in ipairs(items(car)) do s[it.id] = s[it.id] + km * (factor or 1) end
end

-- How many intervals overdue, all items together (0 = nothing overdue).
function M.overdue(car)
  local s, sum = M.ensure(car), 0
  for _, it in ipairs(items(car)) do sum = sum + math.max(0, s[it.id] / it.every - 1) end
  return sum
end

function M.chance(car, km)
  return math.min(M.MAX_CHANCE, M.overdue(car) * M.PER_KM * (km or 1))
end

-- The item that fails in a breakdown: the most overdue one.
function M.worst(car)
  local s, best, bestShare = M.ensure(car), nil, 0
  for _, it in ipairs(items(car)) do
    local share = s[it.id] / it.every
    if share > bestShare then best, bestShare = it, share end
  end
  return best
end

function M.cost(car, id, factor)
  local it = byId[id]
  if not it then return nil end
  return round5(it.cost * (M.TIER_COST[M.tier(car)] or 1) * (factor or 1))
end

-- { items = { { id, name, share, due, soon, cost, kmLeft } }, due = count due, dueCost = cost of what is due }
function M.state(car, factor)
  local s = M.ensure(car)
  local out = { items = {}, due = 0, dueCost = 0 }
  for _, it in ipairs(items(car)) do
    local share = s[it.id] / it.every
    local row = { id = it.id, name = it.name, share = math.floor(share * 100 + 0.5) / 100, due = share >= 1,
      soon = share >= M.SOON, cost = M.cost(car, it.id, factor), kmLeft = math.max(0, math.floor(it.every - s[it.id])) }
    out.items[#out.items + 1] = row
    if row.soon then out.due, out.dueCost = out.due + 1, out.dueCost + row.cost end
  end
  return out
end

-- Service `ids` (a list, or nil for everything due or soon due). Returns ok, message, cost.
function M.service(c, car, ids, factor, where)
  if not car then return false, 'There is no car to service.' end
  local list = {}
  if ids then
    for _, id in ipairs(ids) do if byId[id] then list[#list + 1] = id end end
  else
    for _, row in ipairs(M.state(car).items) do if row.soon then list[#list + 1] = row.id end end
  end
  if #list == 0 then return false, 'Nothing needs a service yet.' end
  local cost, names = 0, {}
  for _, id in ipairs(list) do
    cost = cost + M.cost(car, id, factor)
    names[#names + 1] = byId[id].name:lower()
  end
  if (c.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed).', cost) end
  local label = string.format('%s: %s%s', car.name or 'Car', table.concat(names, ', '), where and (' at ' .. where) or '')
  if not economy.post(c, -cost, 'upkeep', economy.nextId(c, 'upkeep'), label) then return false, 'The payment failed.' end
  local s = M.ensure(car)
  for _, id in ipairs(list) do s[id] = 0 faults.serviced(car, id) end
  -- the service puts right a breakdown of that item (not a seized engine: that takes roadside help)
  local b = car.breakdown
  if type(b) == 'table' and not M.stops(b) then
    for _, id in ipairs(list) do
      if id == b.id then car.breakdown, car.tyreFixDue = nil, id == 'tyres' or nil end
    end
  end
  return true, string.format('Serviced %s (%s) for %d CZK.', car.name or 'the car', table.concat(names, ', '), cost), cost
end

-- A breakdown of the most overdue item: { id, text, cost (what the roadside help costs), wheel, v }.
-- wheel: which wheel fails (tyres, brakes), counted in the car's own wheel list (the game side wraps it round).
function M.breakdown(car, rnd)
  local it = M.worst(car)
  if not it then return nil end
  local wheel = rnd and math.floor(rnd() * 1000) or 0
  return { id = it.id, text = it.breakdown, cost = round5(M.cost(car, it.id) * M.ROADSIDE + M.ROADSIDE_FEE),
    wheel = wheel, v = 2 }
end

-- A breakdown saved before 0.12.4 (it only kept the engine off) becomes the matching new one: a flat tyre, a failed
-- brake or a hot engine. Returns the breakdown (nil when there is none).
function M.normalize(b)
  if type(b) ~= 'table' or not byId[b.id] then return nil end
  if b.v ~= 2 then
    b.v, b.wheel, b.seized = 2, tonumber(b.wheel) or 0, nil
    b.text = byId[b.id].breakdown
  end
  return b
end

-- Does this breakdown keep the engine off? Only a seized engine.
function M.stops(b)
  return type(b) == 'table' and b.id == 'oil' and b.seized == true
end

-- Roadside help: the failed item is serviced; what the wallet cannot cover is owed. Returns paid, owed.
function M.roadside(c, g, car, failure)
  local cost = failure.cost
  local paid = math.max(0, math.min(cost, math.floor(c.money or 0)))
  if paid > 0 then economy.post(c, -paid, 'upkeep', economy.nextId(c, 'upkeep'), 'Roadside help: ' .. byId[failure.id].name:lower()) end
  if paid < cost then garage.addDebt(g, cost - paid, 'roadside', 'Roadside help: ' .. byId[failure.id].name:lower()) end
  M.ensure(car)[failure.id] = 0
  faults.serviced(car, failure.id)
  return paid, cost - paid
end

return M

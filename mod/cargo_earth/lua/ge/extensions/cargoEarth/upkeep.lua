-- Car upkeep: oil, tyres and brakes wear with the kilometres a car drives (you, or a hired driver in it) and are
-- serviced at the firm's headquarters (its workshop takes a share off) or at any fuel station. Skipped service makes a
-- breakdown more likely: the more overdue, the likelier per kilometre. Pure rules: no game calls here.
local economy = require('cargoEarth/economy')
local garage = require('cargoEarth/garage')
local faults = require('cargoEarth/faults')
local M = {}

-- every: km between services (game distances: a long evening of driving is a few hundred km); cost in CZK for a car
-- (halved 2026-11-12: a used car often needs all three at once, which cost over two hours of deliveries)
-- 2026-12-03 (Jan): coolant, clutch, gearbox and engine wear were added (no random faults, Jan), and every price was cut
-- so the average cost per km stayed the same (M.costPerKm; it was 0.304 CZK/km for a car with oil, tyres and brakes).
-- 2026-12-03 (Jan): the world and the cars' mileage are real, so every interval is 1/4 of a real car's (oil 15,000 km,
-- tyres 50,000, brake pads 40,000, coolant 120,000, clutch 150,000, gearbox oil 80,000, engine 250,000); only the
-- prices stay low for the game (the same as before, so upkeep per km went down).
-- 2026-12-03 (Jan): services came too rarely to matter in play, so every interval was cut to a quarter again (1/16 of
-- a real car's), prices kept; then Jan found that a bit often and made each a quarter longer (oil 1,175 km), so upkeep
-- per km is about 3.2 times what it was.
-- big: a repair shop's job (cargoEarth/repairs places), not a fuel station's. engine: only cars with an engine.
M.ITEMS = {
  { id = 'oil', name = 'Oil change', every = 1175, cost = 45, engine = true,
    breakdown = 'Old oil: the hot engine wore its piston rings. May stall or seize.' },
  { id = 'tyres', name = 'Tyres', every = 3905, cost = 225,
    breakdown = 'Worn tyre burst.' },
  { id = 'brakes', name = 'Brakes', every = 3125, cost = 125,
    breakdown = 'Worn brake failed.' },
  { id = 'coolant', name = 'Coolant', every = 9375, cost = 45, engine = true,
    breakdown = 'Old coolant. Overheating.' },
  { id = 'clutch', name = 'Clutch', every = 11720, cost = 445, engine = true, big = true,
    breakdown = 'Clutch worn out. It slips.' },
  { id = 'gearbox', name = 'Gearbox', every = 6250, cost = 445, engine = true, big = true,
    breakdown = 'Gearbox worn out.' },
  { id = 'engine', name = 'Engine overhaul', every = 19530, cost = 665, engine = true, big = true,
    breakdown = 'Engine worn out. Low power.' },
  -- 2026-12-03 (Jan): suspension (shocks, real ~100,000 km) and steering (tie rods and joints, ~120,000 km)
  { id = 'suspension', name = 'Suspension', every = 7815, cost = 335, chassis = true, big = true,
    breakdown = 'Shocks worn out. It bounces.' },
  { id = 'steering', name = 'Steering', every = 9375, cost = 225, chassis = true, big = true,
    breakdown = 'Steering worn out. It pulls.' },
}
-- What wear does in the car (cargoEarth/faults.native, the game's part condition): from WEAR_FROM of the interval the
-- part weakens, down to `worn` when due; after its breakdown, `fail`. (Floors in cargoEarth/gamecar FAULT_VLUA.)
M.WEAR_FROM = 0.7
M.WORN = { clutch = { worn = 0.75, fail = 0.5 }, gearbox = { worn = 0.94, fail = 0.88 }, engine = { worn = 0.75, fail = 0.5 },
  -- the shocks' damping and the steering's speed (cargoEarth/gamecar.applyChassis)
  suspension = { worn = 0.6, fail = 0.3 }, steering = { worn = 0.75, fail = 0.5 } }
M.STEER_PULL = 0.06   -- a steering breakdown: the wheels sit this share of full lock off centre, so the car pulls
M.COOLANT_ENGINE = 0.55   -- an overheating engine (a coolant breakdown)
M.BIG_MIN = { clutch = 90, gearbox = 120, engine = 180, suspension = 120, steering = 60 }   -- play minutes the big jobs take
M.TIER_COST = { car = 1, suv = 1.15, van = 1.3, rigid = 2.4, semi = 3.2,  -- bigger vehicles cost more to service
  -- your own trailers (cargoEarth/trailerpool): tyres and brakes only, by size
  trailer_s = 0.4, trailer_m = 1.2, trailer_l = 1.8 }
-- Trucks go longer between services (Jan): a truck's oil lasts 50,000+ km, its tyres far longer than a car's.
M.TIER_EVERY = { car = 1, suv = 1, van = 1.3, rigid = 2.5, semi = 3, trailer_s = 1, trailer_m = 2.5, trailer_l = 3 }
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
-- Lasting engine damage, the game's own failures (Jan, 2026-12-03), on top of what each breakdown already does:
--   old oil:      the breakdown (hot, rough, stalls) also wears the piston rings (80 % torque, burns oil); the next
--                 breakdown roll makes the rod bearings knock, and the one after seizes the engine;
--   old coolant:  the breakdown (overheating, low power) is a radiator leak, so the engine really runs hot; the next
--                 roll blows the head gasket (coolant pours out: it overheats fast);
--   overhaul overdue: the piston rings wear (it burns oil).
-- A coolant service mends the leak; the rest stays until the engine overhaul (due from then on) or a new engine.
M.KNOCK = 'Rod knock: the old oil wore the bearings. Change the oil now, and get the engine overhauled.'
M.GASKET = 'Head gasket blown: the engine ran too hot. Stop soon, and get the engine overhauled.'
M.RINGS = 'The engine burns oil: worn piston rings. It is due an overhaul.'
-- Marks engine damage on the car: 'rings', 'knock', 'gasket' (the overhaul is due then) or 'leak'. True when it is new.
function M.engineDamage(car, step)
  if type(car) ~= 'table' or M.electric(car) or car.isTrailer then return false end
  car.engineDamage = type(car.engineDamage) == 'table' and car.engineDamage or {}
  if car.engineDamage[step] then return false end
  car.engineDamage[step] = true
  if step ~= 'leak' then
    local s = M.ensure(car)
    local every = M.every(car, 'engine')
    if s.engine and s.engine < every then s.engine = every end   -- the overhaul is due now
  end
  return true
end
-- A worn-out engine and gearbox ignored (Jan): like old oil, they end badly. The engine wears its piston rings, then
-- seizes (a tow to a workshop); the gearbox breaks (the game's own gearbox at no integrity: it will not drive; a tow).
M.ENGINE_SEIZED = 'The worn-out engine seized. It needs a tow to a workshop.'
M.GEARBOX_BROKEN = 'The worn-out gearbox broke. It needs a tow to a workshop.'
M.SEIZED = 'The engine seized: the oil change was long overdue. It will not start until roadside help comes.'
M.STARTER_WEAR = { oil = 0.6, tyres = 0.5, brakes = 0.4, coolant = 0.5, clutch = 0.5, gearbox = 0.4, engine = 0.5,
  suspension = 0.6, steering = 0.5 }   -- a beat-up starter car starts with this much used

local byId = {}
for _, it in ipairs(M.ITEMS) do byId[it.id] = it end
M.byId = byId
-- A trailer: tyres and brakes only. An electric car has no engine (no oil, coolant, clutch, gearbox, engine).
local TRAILER_ITEMS, ELECTRIC_ITEMS = {}, {}
for _, it in ipairs(M.ITEMS) do
  if not it.engine and not it.chassis then TRAILER_ITEMS[#TRAILER_ITEMS + 1] = it end
  if not it.engine then ELECTRIC_ITEMS[#ELECTRIC_ITEMS + 1] = it end
end
-- An electric car: every tank it has is a battery (cargoEarth/fuel).
function M.electric(car)
  local tanks = type(car) == 'table' and type(car.fuel) == 'table' and type(car.fuel.tanks) == 'table' and car.fuel.tanks
  if not tanks or not next(tanks) then return false end
  for _, t in pairs(tanks) do if type(t) ~= 'table' or t.kind ~= 'electric' then return false end end
  return true
end
local function items(car)
  if type(car) == 'table' and car.isTrailer then return TRAILER_ITEMS end
  if M.electric(car) then return ELECTRIC_ITEMS end
  return M.ITEMS
end
M.items = items

local function round5(x) return math.floor(x / 5 + 0.5) * 5 end

-- km between services of an item for this vehicle (trucks go longer, M.TIER_EVERY). it: the item or its id.
function M.every(car, it)
  if type(it) ~= 'table' then it = byId[it] end
  if not it then return math.huge end
  return it.every * (M.TIER_EVERY[M.tier(car)] or 1)
end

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

-- A used car's parts were serviced now and then over its life (Jan, 2026-12-03): each item is somewhere in its own
-- interval, never more than USED_MAX of it, and never more than the car's odometer (a part never serviced has done
-- only the car's km). A worse car tends to be further along. The same car always gets the same numbers. The listing's
-- own faults (faults.lua: oil, tyres or brakes overdue) are shown in the ad and still come on top.
M.USED_MAX = 0.6
local function hash(str)
  local h = 5381
  for i = 1, #str do h = (h * 33 + str:byte(i)) % 2147483647 end
  return h
end
function M.usedShare(car, id)
  local condition = math.max(0, math.min(1, tonumber(car.condition) or 1))
  if condition >= 1 and (tonumber(car.km) or 0) <= 0 then return 0 end   -- a new car
  local r = (hash(table.concat({ tostring(car.model), tostring(car.key), tostring(car.km), tostring(car.paid), id }, '|'))
    % 10007) / 10006
  return M.USED_MAX * r ^ (0.5 + 1.5 * condition)
end
local function usedKm(car, it)
  local km = M.usedShare(car, it.id) * M.every(car, it)
  local odo = tonumber(car.km)
  if odo and odo >= 0 then km = math.min(km, odo) end
  return km
end

-- km since each service, created on first use. A starter car comes worn, a used car as M.usedShare says.
-- SERVICE_SCALE: the intervals' version. A car saved under the longer ones keeps its share of each interval (a car half
-- way to its oil change is still half way), so no older save finds everything overdue at once.
M.SERVICE_SCALE = 3
-- what km since a service are multiplied by, saved under each older version (none = the 1/4-of-real intervals)
local FROM = { [2] = 1.25 }
local OLDEST = 0.25 * 1.25
local function factor(scale) return FROM[scale] or OLDEST end
-- A save from a released version (0.12.3 and older): only oil, tyres and brakes, at these km for every vehicle. Each
-- keeps its share of the interval (an oil change 80 % due is still 80 % due).
M.RELEASED_EVERY = { oil = 800, tyres = 2500, brakes = 1600 }
local function released(car)
  if car.serviceScale ~= nil then return false end
  for id in pairs(car.service) do if not M.RELEASED_EVERY[id] then return false end end   -- a dev save (coolant, clutch...)
  return true
end
local function rescale(car)
  if type(car.service) == 'table' and car.serviceScale ~= M.SERVICE_SCALE then
    if released(car) then
      for id, v in pairs(car.service) do
        if tonumber(v) then car.service[id] = tonumber(v) / M.RELEASED_EVERY[id] * M.every(car, id) end
      end
    else
      local f = factor(car.serviceScale)
      for id, v in pairs(car.service) do if tonumber(v) then car.service[id] = tonumber(v) * f end end
    end
    car.serviceScale = M.SERVICE_SCALE
  end
end
function M.ensure(car)
  rescale(car)
  if type(car.service) ~= 'table' then
    car.service = {}
    car.serviceScale = M.SERVICE_SCALE
    for _, it in ipairs(items(car)) do
      car.service[it.id] = car.starter and M.STARTER_WEAR[it.id] and M.STARTER_WEAR[it.id] * M.every(car, it) or usedKm(car, it)
    end
  end
  for _, it in ipairs(items(car)) do
    local v = tonumber(car.service[it.id])
    if car.service[it.id] == nil then v = usedKm(car, it) end   -- an item added later (coolant, clutch...)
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
  for _, it in ipairs(items(car)) do sum = sum + math.max(0, s[it.id] / M.every(car, it) - 1) end
  return sum
end

function M.chance(car, km)
  return math.min(M.MAX_CHANCE, M.overdue(car) * M.PER_KM * (km or 1))
end

-- The chance this one item goes a step further while it is broken down (another wheel, the next engine failure): by how
-- far that item itself is overdue.
function M.itemChance(car, id, km)
  local it = byId[id]
  if not it then return 0 end
  local share = (M.ensure(car)[id] or 0) / M.every(car, it)
  return math.min(M.MAX_CHANCE, math.max(0, share - 1) * M.PER_KM * (km or 1))
end

-- Worn tyres and brakes (Jan): each wheel has its own chance, so ignored, more of them go, up to all of
-- them. The wheels a breakdown hit, counted the way the car side counts (cargoEarth/gamecar WHEEL_VLUA wraps them round its wheels).
function M.wheelsOf(b)
  if type(b) ~= 'table' then return {} end
  if type(b.wheels) == 'table' and #b.wheels > 0 then return b.wheels end
  return { tonumber(b.wheel) or 0 }
end
-- How many wheels can go (Jan: every wheel a truck or trailer has): the vehicle's own count once its report was read
-- (car.wheelCount), else a typical count for its class.
M.WHEELS_BY_TIER = { car = 4, suv = 4, van = 4, rigid = 6, semi = 10, trailer_s = 2, trailer_m = 4, trailer_l = 6 }
function M.maxWheels(car)
  local n = type(car) == 'table' and tonumber(car.wheelCount)
  if n and n >= 1 then return math.floor(n) end
  return M.WHEELS_BY_TIER[M.tier(car)] or 4
end
-- One more wheel goes (the next one round from the first, so no wheel twice). True when it did; false once all are gone.
function M.moreWheel(car, b)
  local list = M.wheelsOf(b)
  if #list >= M.maxWheels(car) then return false end   -- every wheel it has, none twice (Codex)
  local first = tonumber(b.wheel) or 0
  local copy = {}
  for i, w in ipairs(list) do copy[i] = w end
  b.wheels = copy
  b.wheels[#b.wheels + 1] = first + #list
  -- a car's wheel costs a whole service more; a truck's many wheels share it (a service covers them all)
  b.cost = (tonumber(b.cost) or 0) + round5(M.cost(car, b.id) * math.min(1, 4 / M.maxWheels(car)))
  return true
end

-- The item that fails in a breakdown: the most overdue one.
function M.worst(car)
  local s, best, bestShare = M.ensure(car), nil, 0
  for _, it in ipairs(items(car)) do
    local share = s[it.id] / M.every(car, it)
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
    local share = s[it.id] / M.every(car, it)
    local row = { id = it.id, name = it.name, share = math.floor(share * 100 + 0.5) / 100, due = share >= 1,
      soon = share >= M.SOON, cost = M.cost(car, it.id, factor), kmLeft = math.max(0, math.floor(M.every(car, it) - s[it.id])) }
    out.items[#out.items + 1] = row
    if row.soon then out.due, out.dueCost = out.due + 1, out.dueCost + row.cost end
  end
  return out
end

-- Service `ids` (a list, or nil for everything due or soon due). Returns ok, message, cost.
-- What a service of `ids` (nil: everything due or soon) covers and costs: list, cost, names. nil when nothing.
function M.quote(car, ids, factor)
  local list = {}
  if ids then
    for _, id in ipairs(ids) do if byId[id] then list[#list + 1] = id end end
  else
    for _, row in ipairs(M.state(car).items) do if row.soon then list[#list + 1] = row.id end end
  end
  if #list == 0 then return nil end
  local cost, names = 0, {}
  for _, id in ipairs(list) do
    cost = cost + M.cost(car, id, factor)
    names[#names + 1] = byId[id].name:lower()
  end
  return list, cost, names
end
function M.service(c, car, ids, factor, where)
  if not car then return false, 'There is no car to service.' end
  local list, cost, names = M.quote(car, ids, factor)
  if not list then return false, 'Nothing needs a service yet.' end
  if (c.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed).', cost) end
  local label = string.format('%s: %s%s', car.name or 'Car', table.concat(names, ', '), where and (' at ' .. where) or '')
  if not economy.post(c, -cost, 'upkeep', economy.nextId(c, 'upkeep'), label) then return false, 'The payment failed.' end
  local s = M.ensure(car)
  for _, id in ipairs(list) do
    s[id] = 0
    faults.serviced(car, id)
    if id == 'engine' then car.engineDamage = nil end   -- the overhaul puts in new rings, bearings and gasket
    if id == 'coolant' and type(car.engineDamage) == 'table' then
      car.engineDamage.leak = nil   -- the radiator is mended
      if not next(car.engineDamage) then car.engineDamage = nil end
    end
  end
  -- the service puts right a breakdown of that item (not an oil-seized engine: that takes roadside help; a worn-out
  -- engine that seized is the workshop's overhaul)
  local b = car.breakdown
  if type(b) == 'table' and (not M.stops(b) or M.big(b)) then
    for _, id in ipairs(list) do
      if id == b.id then car.breakdown, car.tyreFixDue = nil, id == 'tyres' or nil end
    end
  end
  return true, string.format('Serviced %s (%s) for %d CZK.', car.name or 'the car', table.concat(names, ', '), cost), cost
end

-- A new engine or gearbox from the parts shop (cargoEarth/garage.wearSwaps): what it renews, and the least such a part
-- costs (Jan: never cheaper than the rebuild it replaces; a new part costs NEW_PART times the job).
M.RENEWS = { engine = { 'engine', 'oil', 'coolant' }, gearbox = { 'gearbox', 'clutch' } }
M.REBUILD = { engine = { 'engine' }, gearbox = { 'gearbox', 'clutch' } }
M.NEW_PART = 1.5
function M.newPartFloors(car)
  if not car or M.electric(car) then return nil end
  local out = {}
  for kind, ids in pairs(M.REBUILD) do
    local sum = 0
    for _, id in ipairs(ids) do sum = sum + M.cost(car, id) end
    out[kind] = round5(sum * M.NEW_PART)
  end
  return out
end

-- The wear of what a kind renews: { id = km }, to keep with a part taken off (and put back when it is fitted again).
function M.partWear(car, kind)
  local s, out = M.ensure(car), {}
  for _, id in ipairs(M.RENEWS[kind] or {}) do if byId[id] then out[id] = s[id] or 0 end end
  out._scale = M.SERVICE_SCALE
  if kind == 'engine' and type(car.engineDamage) == 'table' then out._oil = car.engineDamage end
  -- its fault (a used car's misfire) and its breakdown go with it too, so a swap away and back mends nothing (Codex)
  if type(car.faults) == 'table' and car.faults[kind] then out._fault = car.faults[kind] end
  local b = car.breakdown
  if type(b) == 'table' then
    for _, id in ipairs(M.RENEWS[kind] or {}) do if b.id == id then out._breakdown = b end end
  end
  return out
end

-- How worn a spare's kept wear is: the shares of their intervals added up (only the items it renews, its km converted
-- from the intervals it was taken off under). For picking the least worn spare to sell.
function M.spareWorn(wear)
  local sum = 0
  if type(wear) ~= 'table' then return 0 end
  local f = wear._scale ~= M.SERVICE_SCALE and factor(wear._scale) or 1
  for id, v in pairs(wear) do
    if byId[id] and tonumber(v) then sum = sum + tonumber(v) * f / byId[id].every end
  end
  return sum
end

-- Fit an engine or gearbox: new (wear nil: as new), or a used one with its kept wear. The old part's faults and
-- breakdown go with it.
function M.fitPart(car, kind, wear)
  local s, ids = M.ensure(car), M.RENEWS[kind] or {}
  local b = car.breakdown
  if type(car.faults) == 'table' then car.faults[kind] = nil end   -- a used car's engine or gearbox fault goes with it (Codex)
  if kind == 'engine' then car.engineDamage = wear and type(wear._oil) == 'table' and wear._oil or nil end
  for _, id in ipairs(ids) do
    if byId[id] and s[id] ~= nil then
      local kept = wear and tonumber(wear[id])
      if kept and wear._scale ~= M.SERVICE_SCALE then kept = kept * factor(wear._scale) end   -- taken off under the longer intervals
      s[id] = wear and (kept or s[id]) or 0
      faults.serviced(car, id)
      if type(b) == 'table' and b.id == id then car.breakdown = nil end
    end
  end
  -- a used one brings its own fault and breakdown back
  if wear and wear._fault then car.faults = car.faults or {} car.faults[kind] = wear._fault end
  if wear and type(wear._breakdown) == 'table' and not car.breakdown then car.breakdown = wear._breakdown end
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
  return type(b) == 'table' and (b.id == 'oil' or b.id == 'engine') and b.seized == true
end

-- Is it a repair shop's job (a worn clutch, gearbox, engine, suspension or steering)? Roadside help cannot fix it.
function M.big(b)
  local it = type(b) == 'table' and byId[b.id]
  return it and it.big == true or false
end

-- What wear does in the car: { clutch, gearbox, engine } integrities, { suspension, steering } shares and steeringPull
-- (nil when all as new).
function M.nativeWear(car)
  if type(car) ~= 'table' or type(car.service) ~= 'table' then return nil end
  rescale(car)
  local out
  local b = type(car.breakdown) == 'table' and car.breakdown or nil
  for id, w in pairs(M.WORN) do
    local it = byId[id]
    local used = tonumber(car.service[id])
    local level = 1
    if b and b.id == id then level = w.fail
    elseif used and it then
      local share = used / M.every(car, it)
      if share >= 1 then level = w.worn
      elseif share > M.WEAR_FROM then level = 1 - (1 - w.worn) * (share - M.WEAR_FROM) / (1 - M.WEAR_FROM) end
    end
    if level < 1 then
      out = out or {}
      out[id] = math.floor(level * 1000 + 0.5) / 1000
    end
  end
  if b and b.id == 'coolant' then
    out = out or {}
    out.engine = math.min(out.engine or 1, M.COOLANT_ENGINE)
  end
  if b and b.id == 'steering' then   -- worn out: the car pulls to one side (which side: the breakdown's wheel roll)
    out = out or {}
    out.steeringPull = ((tonumber(b.wheel) or 0) % 2 == 0 and 1 or -1) * M.STEER_PULL
  end
  return out
end

-- The average upkeep cost per km of a car (every service by its interval): Jan's rule that the new wear must not
-- raise it (the game's own clutch heat punishes hard launches; no extra wear for them here).
function M.costPerKm(car)
  local sum = 0
  for _, it in ipairs(items(car)) do sum = sum + M.cost(car, it.id) / M.every(car, it) end
  return sum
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

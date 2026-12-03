-- cargoEarth/repairs: what is wrong with the car, and how it is put right (issue #241; Jan, 2026-12-01).
--
-- One list for wear and crashes. Wear is the mod's own breakdowns (cargoEarth/upkeep: a worn tyre gone flat, a worn
-- brake, old oil); a crash is what the game flags after a hit (vehicleState.report: flat tyres, broken wheels and
-- brakes, the engine's damage flags, broken powertrain parts, parts that need replacing). A flat from wear and a flat
-- from a crash look the same in the car; the list says which is which, and every fix works on both:
--   * a spare tyre (only on cars that carry a real one, Jan) fixes one flat tyre, worn or crashed, in SPARE_MIN;
--     a new spare is bought at a fuel station afterwards (SPARE_COST share of a tyre service);
--   * an oil top-up only for an engine losing oil through a crash (a cracked oil pan): old oil needs an oil change,
--     not more oil (Jan);
--   * roadside help for a wear breakdown (paid; an insured car gets one free call every FREE_ROADSIDE_S of play);
--   * the crash bill split by part: "Make it drivable" mends what makes the car go, stop and steer (DRIVE_WORDS),
--     "Full repair" mends the body too. The bill stays the game's damage number (cargoEarth/garage); its drivable
--     share is the drivable parts' share of the damaged parts' value, but never less than the flagged problems'
--     own prices (a crash puncture shows no damage number).
-- Every fix takes play time (cargoEarth/core skips it with a fade): order timers keep running.
-- Part B (Jan, 2026-12-01): where a repair can be done. Small jobs (tyres, wheels, brakes, radiator, oil leaks,
-- exhaust) at a fuel station, a repair shop, home or the headquarters; big ones (engine, drivetrain, suspension,
-- steering, body) only at a repair shop, home or the headquarters. A tow takes the car there: a call-out fee and a
-- price per km; an insured car's free roadside call covers the first TOW_FREE_KM. Body work left unrepaired costs
-- passenger jobs (taxi, bus, coach) a star once it is big enough; deliveries never care.
-- Pure rules: no game calls here.
local M = {}

M.SPARE_MIN = 10           -- minutes to fit the spare
M.SPARE_COST = 0.25        -- a new spare: a quarter of a tyre service
M.TOPUP_MIN = 5
M.TOPUP_COST = 40
M.ROADSIDE_MIN = 30        -- roadside help comes and works
M.FREE_ROADSIDE_S = 3600   -- an insured car: one free roadside call per hour of play (Jan, 2026-12-01)
-- Repair time: a base, then minutes per damaged part, capped
M.DRIVABLE_MIN, M.DRIVABLE_PER, M.DRIVABLE_MAX = 15, 10, 90
M.FULL_MIN, M.FULL_PER, M.FULL_MAX = 20, 8, 150
M.FULL_PER_BILL = 0.04     -- and a minute for every 25 CZK of body work
M.DEFAULT_VALUE = 100      -- a part the shop does not price weighs this much
-- Where repairs happen (part B)
M.PLACES = { small = { station = true, shop = true, home = true, hq = true }, big = { shop = true, home = true, hq = true } }
M.SHOP_RADIUS_KM = 0.15    -- this close to a repair shop's point counts as being there
M.TOW_FEE, M.TOW_PER_KM, M.TOW_FREE_KM = 200, 20, 40
M.TOW_ROAD = 1.3           -- straight km to road km
M.TOW_KMH = 50             -- the tow truck's average, plus TOW_WAIT minutes to arrive and load
M.TOW_WAIT = 20
M.TOW_MAX_KM = 60          -- places further than this are not offered (home and HQ always are)
M.TOW_PICKS = 3            -- how many of the nearest places are listed
M.DENT_STAR_BILL = 400     -- passenger jobs: a star off while this much body work is left unrepaired

-- Small jobs: what a fuel station can fix.
M.SMALL_WORDS = {}
for w in ([[wheel wheels tire tires tyre tyres hub hubs brake brakes radiator exhaust]]):gmatch('%a+') do M.SMALL_WORDS[w] = true end

-- Words in a part's name that make it a part the car needs to drive (split on _ and digits).
M.DRIVE_WORDS = {}
for w in ([[engine radiator transmission gearbox clutch differential diff driveshaft halfshaft axle hub hubs wheel
  wheels tire tires tyre tyres brake brakes suspension strut struts shock shocks spring springs coilover coilovers
  damper dampers steering rack swaybar knuckle subframe crossmember fueltank tank oilpan intake exhaust turbo
  supercharger intercooler coolant leaf leafsprings trailingarm controlarm arms driveline transfercase rangebox
  powersteering motor battery]]):gmatch('%a+') do M.DRIVE_WORDS[w] = true end

local function round5(x) return math.floor(x / 5 + 0.5) * 5 end

local function words(name)
  local out = {}
  for w in tostring(name or ''):lower():gmatch('%a+') do out[#out + 1] = w end
  return out
end

function M.smallPart(name)
  for _, w in ipairs(words(name)) do
    if M.SMALL_WORDS[w] then return true end
  end
  return false
end

-- Is this part one the car needs to go, stop and steer? (Not a spare wheel in the boot.)
function M.drivePart(name)
  local low = tostring(name or ''):lower()
  if low:find('spare', 1, true) then return false end
  for _, w in ipairs(words(name)) do
    if M.DRIVE_WORDS[w] then return true end
  end
  return false
end

-- Does the car carry a real spare tyre? (BeamNG cars like the Pigeon have a spare tire part; a water-filled ballast
-- tyre or an empty holder is not one.)
function M.spareName(parts)
  for _, name in ipairs(type(parts) == 'table' and parts or {}) do
    local low = tostring(name):lower()
    if low:find('spare', 1, true) and (low:find('tire', 1, true) or low:find('tyre', 1, true) or low:find('wheel', 1, true))
      and not low:find('ballast', 1, true) and not low:find('holder', 1, true) then
      return name
    end
  end
end

-- The tyre parts a fitted spare replaces (left as new when the car's damage goes back on).
function M.tyreParts(parts)
  local out = {}
  for _, name in ipairs(type(parts) == 'table' and parts or {}) do
    local low = tostring(name):lower()
    if (low:find('tire', 1, true) or low:find('tyre', 1, true)) and not low:find('spare', 1, true) then out[name] = true end
  end
  return out
end

-- Every fitted part a drivable repair leaves as new.
function M.driveParts(parts)
  local out = {}
  for _, name in ipairs(type(parts) == 'table' and parts or {}) do
    if M.drivePart(name) then out[name] = true end
  end
  return out
end

-- The game's engine flags: what the player reads, how much it weighs on the bill (CZK at least), and whether a
-- top-up helps (oil lost through a crash).
M.ENGINE = {
  radiatorLeak = { name = 'Radiator leak', text = 'Overheating', cost = 150, small = true },
  oilpanLeak = { name = 'Oil pan leak', text = 'Losing oil', cost = 120, small = true, topUp = true },
  oilRadiatorLeak = { name = 'Oil cooler leak', text = 'Losing oil slowly', cost = 120, small = true, topUp = true },
  headGasketDamaged = { name = 'Head gasket blown', text = 'Losing coolant', cost = 300 },
  pistonRingsDamaged = { name = 'Piston rings damaged', text = 'Burning oil', cost = 400 },
  rodBearingsDamaged = { name = 'Rod bearings damaged', text = 'Knocking', cost = 500 },
  engineLockedUp = { name = 'Engine seized', text = 'Workshop only', cost = 700 },
  blockMelted = { name = 'Engine destroyed', text = 'Block melted', cost = 900 },
  cylinderWallsMelted = { name = 'Engine destroyed', text = 'Cylinders melted', cost = 900 },
  engineHydrolocked = { name = 'Engine hydrolocked', text = 'Water in the engine', cost = 600 },
  catastrophicOverrevDamage = { name = 'Engine over-revved', text = 'Badly damaged', cost = 600 },
  catastrophicOverTorqueDamage = { name = 'Engine overloaded', text = 'Badly damaged', cost = 600 },
  exhaustBroken = { name = 'Exhaust broken', text = 'Loud', cost = 80, small = true },
}
-- (flags that only describe the effect: shown with their cause, not on their own)
M.EFFECT = { starvedOfOil = 'oil', oilLevelCritical = 'oil', coolantOverheating = 'heat', engineReducedTorque = true,
  engineDisabled = true }
M.TYRE_COST, M.WHEEL_COST, M.BRAKE_COST, M.DEVICE_COST = 75, 150, 90, 250

local function wheelLabel(w) return tostring(w and w.name or '?') end

-- The wheel a wear breakdown hit: counted the way the car side counts (sorted wheels, wrapped round).
function M.wearWheel(b, wheels)
  if type(b) ~= 'table' or type(b.wheel) ~= 'number' or #wheels == 0 then return nil end
  return math.floor(b.wheel) % #wheels + 1
end

-- The list. car: the career car (breakdown); rep: the car side's report (nil: not read yet); bill: the crash repair
-- bill (garage g.repair); values: { [part] = { name, value } } from the parts shop; tyreCost: a tyre service's price.
-- Returns { rows = { { id, cause = 'wear'|'crash', drive = bool, name, text, wheel, topUp, cost } }, flats, spare... }
function M.problems(car, rep, bill, values, tyreCost)
  values = values or {}
  local rows = {}
  local b = type(car) == 'table' and car.breakdown or nil
  local wheels = type(rep) == 'table' and type(rep.wheels) == 'table' and rep.wheels or {}
  local wearIdx = b and (b.id == 'tyres' or b.id == 'brakes') and M.wearWheel(b, wheels) or nil
  -- every wheel the wear breakdown hit (more go when it is ignored): none of them is a crash (Codex)
  local worn = {}
  if wearIdx then
    for _, n in ipairs(require('cargoEarth/upkeep').wheelsOf(b)) do worn[math.floor(n) % #wheels + 1] = true end
  end
  if type(b) == 'table' then
    local where = wearIdx and wheels[wearIdx] and (' (' .. wheelLabel(wheels[wearIdx]) .. ')') or ''
    local names = { tyres = 'Worn tyre burst', brakes = 'Worn brake failed',
      oil = b.seized and 'Engine seized (old oil)' or 'Old oil, overheating', coolant = 'Old coolant',
      clutch = 'Clutch worn out', gearbox = 'Gearbox worn out', engine = 'Engine worn out',
      suspension = 'Shocks worn out', steering = 'Steering worn out' }
    local texts = { tyres = 'Pulls to one side', brakes = 'Pulls when braking', oil = 'May stall or seize',
      coolant = 'Overheating', clutch = 'Slips', gearbox = 'Drags', engine = 'Low power', suspension = 'Bounces',
      steering = 'Pulls to one side' }
    local big = require('cargoEarth/upkeep').big(b)
    rows[#rows + 1] = { id = 'wear', cause = 'wear', drive = true, name = (names[b.id] or 'Breakdown') .. where,
      text = texts[b.id] or b.text, wheel = wearIdx, roadside = not big, wearId = b.id,
      small = not big }
  end
  local flats = {}
  for i, w in ipairs(wheels) do
    local wornFlat = worn[i] and b and b.id == 'tyres'
    if w.flat then flats[#flats + 1] = i end
    if w.flat and not wornFlat then
      rows[#rows + 1] = { id = 'flat:' .. i, cause = 'crash', drive = true, name = 'Flat tyre (' .. wheelLabel(w) .. ')',
        text = 'Puncture', wheel = i, cost = M.TYRE_COST, small = true }
    end
    if w.broken then
      rows[#rows + 1] = { id = 'wheel:' .. i, cause = 'crash', drive = true, name = 'Broken wheel (' .. wheelLabel(w) .. ')',
        text = 'Bent', wheel = i, cost = M.WHEEL_COST, small = true }
    elseif w.brake and not (worn[i] and b and b.id == 'brakes') then
      rows[#rows + 1] = { id = 'brake:' .. i, cause = 'crash', drive = true, name = 'Broken brake (' .. wheelLabel(w) .. ')',
        text = 'Pulls when braking', wheel = i, cost = M.BRAKE_COST, small = true }
    end
  end
  local engine, seenName = type(rep) == 'table' and rep.engine or {}, {}
  local oilLow = false
  for _, f in ipairs(engine) do if M.EFFECT[f] == 'oil' then oilLow = true end end
  -- worn-out damage (cargoEarth/upkeep.engineDamage, a wear-broken gearbox) shows up in the game's own flags too: it is
  -- wear, fixed by the overhaul or a coolant service, never a crash row to pay for (Codex)
  local ed = type(car) == 'table' and type(car.engineDamage) == 'table' and car.engineDamage or {}
  local wornFlag = { pistonRingsDamaged = ed.rings, rodBearingsDamaged = ed.knock, headGasketDamaged = ed.gasket,
    radiatorLeak = ed.leak }
  for _, f in ipairs(engine) do
    local e = M.ENGINE[f]
    if e and wornFlag[f] and not seenName[e.name] then
      seenName[e.name] = true
      rows[#rows + 1] = { id = 'worn:' .. f, cause = 'wear', name = e.name,
        text = f == 'radiatorLeak' and 'Coolant service' or 'Engine overhaul', big = f ~= 'radiatorLeak' or nil }
    end
  end
  for _, f in ipairs(engine) do
    local e = M.ENGINE[f]
    if e and not wornFlag[f] and not seenName[e.name] then
      seenName[e.name] = true
      rows[#rows + 1] = { id = 'engine:' .. f, cause = 'crash', drive = true, name = e.name,
        text = e.text .. ((e.topUp and oilLow) and ' · oil critical' or ''), topUp = e.topUp or nil, cost = e.cost, small = e.small or nil }
    end
  end
  local gearboxWorn = type(b) == 'table' and b.id == 'gearbox' and b.broken
  for _, d in ipairs(type(rep) == 'table' and rep.devices or {}) do
    local n = tostring(d):lower()
    if gearboxWorn and (n:find('gearbox') or n:find('transmission') or n:find('clutch') or n:find('torqueconverter')) then
      -- the worn-out gearbox broke: its breakdown row says so, the workshop rebuilds it
    else
    rows[#rows + 1] = { id = 'device:' .. d, cause = 'crash', drive = true, name = 'Broken ' .. tostring(d):gsub('(%l)(%u)', '%1 %2'):lower(),
      text = 'Drivetrain', cost = M.DEVICE_COST }
    end
  end
  local weights = { drive = 0, body = 0 }
  for _, part in ipairs(type(rep) == 'table' and rep.replace or {}) do
    local info = values[part] or {}
    local drive = M.drivePart(part)
    local w = math.max(1, tonumber(info.value) or M.DEFAULT_VALUE)
    weights[drive and 'drive' or 'body'] = weights[drive and 'drive' or 'body'] + w
    rows[#rows + 1] = { id = 'part:' .. part, cause = 'crash', drive = drive, part = part,
      name = info.name or part, text = drive and 'Needs replacing' or 'Body damage', small = drive and M.smallPart(part) or nil }
  end
  -- the crash bill split: the drivable share of the damaged parts, and at least the flagged problems' prices
  bill = math.max(0, tonumber(bill) or 0)
  local flagged, flaggedN, driveRows = 0, 0, 0
  for _, r in ipairs(rows) do
    if r.cause == 'crash' and r.drive then
      driveRows = driveRows + 1
      if r.cost then flagged, flaggedN = flagged + r.cost, flaggedN + 1 end
    end
  end
  local share
  if weights.drive + weights.body > 0 then share = weights.drive / (weights.drive + weights.body)
  else share = 0 end   -- no damaged parts read: the bill is body work (dents); the flagged problems cost their own (Codex)
  local drivable = driveRows > 0 and round5(math.max(bill * share, flagged)) or 0
  local full = math.max(round5(bill), drivable)
  local bodyParts = 0
  for _, r in ipairs(rows) do if r.cause == 'crash' and not r.drive then bodyParts = bodyParts + 1 end end
  local out = { rows = rows, flats = flats, drivable = drivable, full = full, share = share, driveRows = driveRows,
    bodyParts = bodyParts, bill = bill }
  out.drivableMin = driveRows > 0 and math.min(M.DRIVABLE_MAX, M.DRIVABLE_MIN + M.DRIVABLE_PER * driveRows) or 0
  out.fullMin = full > 0 and math.min(M.FULL_MAX, M.FULL_MIN + M.FULL_PER * (driveRows + bodyParts)
    + math.floor(math.max(0, full - drivable) * M.FULL_PER_BILL)) or 0
  -- the spare: one flat tyre (worn or crashed) on a car with a real spare that is still in the boot
  out.spare = type(rep) == 'table' and M.spareName(rep.parts) or nil
  out.spareUsed = type(car) == 'table' and car.spareUsed == true or nil
  out.canSpare = out.spare ~= nil and not out.spareUsed and #flats == 1 or false
  out.spareCost = round5((tonumber(tyreCost) or 300) * M.SPARE_COST)
  for _, r in ipairs(rows) do if r.topUp then out.canTopUp = true end end
  -- where each repair can be done: 'small' (a fuel station too) or 'big' (a repair shop, home, the headquarters)
  -- a damage bill with no part to replace is body work (dents); with no report yet, assume the worst (Codex: a bill
  -- alone is no proof of body damage when every damaged part is a small job)
  local partRows = 0
  for _, r in ipairs(rows) do if r.part then partRows = partRows + 1 end end
  out.drivableNeed = 'small'
  out.fullNeed = bill > 0 and (type(rep) ~= 'table' or partRows == 0) and 'big' or 'small'
  for _, r in ipairs(rows) do
    if r.cause == 'crash' and not r.small then
      out.fullNeed = 'big'
      if r.drive then out.drivableNeed = 'big' end
    end
  end
  return out
end

-- Can this job ('small' | 'big') be done at this place ('station' | 'shop' | 'home' | 'hq' | nil)?
function M.canHere(need, place)
  return place ~= nil and (M.PLACES[need or 'big'] or M.PLACES.big)[place] == true
end
-- Where to go for it, for the message.
function M.whereText(need)
  return need == 'small' and 'Go to a fuel station or workshop.' or 'Go to a workshop, home or HQ.'
end

-- A tow over straight km: road km, price, minutes. free: the insured free call (covers TOW_FREE_KM).
function M.tow(straightKm, free)
  local km = math.max(0, (tonumber(straightKm) or 0) * M.TOW_ROAD)
  local cost = free and math.max(0, km - M.TOW_FREE_KM) * M.TOW_PER_KM or M.TOW_FEE + km * M.TOW_PER_KM
  local minutes = math.min(240, M.TOW_WAIT + km / M.TOW_KMH * 60)
  return { km = math.floor(km * 10 + 0.5) / 10, cost = round5(cost), min = math.floor(minutes + 0.5), free = free or nil }
end

-- Stars a passenger takes off for a dented car: body work left unrepaired (crash damage since you bought it).
function M.dentStars(bodyBill)
  return (tonumber(bodyBill) or 0) >= M.DENT_STAR_BILL and 1 or 0
end

-- Can this car's roadside call be free now? An insured car, once per FREE_ROADSIDE_S of play.
function M.freeRoadside(car, insured, now)
  if not insured or type(car) ~= 'table' then return false end
  local last = tonumber(car.freeRoadsideAt)
  return not last or (now or 0) - last >= M.FREE_ROADSIDE_S or (now or 0) < last
end
-- Minutes until the next free call (0 when it is free now or the car is not insured).
function M.freeRoadsideIn(car, insured, now)
  if not insured or M.freeRoadside(car, insured, now) then return 0 end
  return math.ceil((M.FREE_ROADSIDE_S - ((now or 0) - car.freeRoadsideAt)) / 60)
end

-- The fade text while time passes: { title, text, minutes }.
function M.timeText(what, minutes)
  local m = math.max(1, math.floor((minutes or 0) + 0.5))
  local span = m >= 60 and string.format('%d h %02d min', math.floor(m / 60), m % 60) or string.format('%d min', m)
  return { title = what, text = '+' .. span, minutes = m }
end

return M

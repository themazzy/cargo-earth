-- cargoEarth/garage: the courier's own car. A career starts in a cheap old car with little money; the car's real
-- BeamNG parts are bought and swapped in the garage, repairs cost money (a free repair from the pause menu becomes
-- debt), and better cars are bought used with the old one traded in. Pure logic: every game call goes through an adapter G (cargoEarth/gamecar in the game,
-- stubs in the tests).
--
-- G (all may return nil when the game can't answer):
--   G.vehicle()                 -> { model, slotPartMap = { [slotPath] = partName }, tree = partsTree, ioCtx } (player)
--   G.part(ioCtx, name)         -> the part's jbeam table ({ information = { name, value }, slots2 | slots, slotType })
--   G.compatible(ioCtx, slotDef)-> list of part names that fit the slot
--   G.applyTree(tree)           -> puts the parts tree on the player's car (the game respawns it)
--   G.applyConfig(v, config)    -> respawns that specific vehicle with a complete config
--   G.configs()                 -> list of { model, key, name, value, brand, type } of every car config
--   G.spawn(model, key)         -> replaces the player's car
--   G.repair()                  -> fixes the player's car
--   G.modelExists(model)        -> false when that vehicle model is not installed (a removed mod), nil when unknown
--
-- Slot paths are the game's: '/' is the car's main part, '/pigeon_engine/' the engine slot under it, and so on; the
-- slot's id is the path's last name, its parent the path without it.
local M = {}

M.USED_CAR = 0.6             -- used cars cost this share of their value
M.TRADE_IN = 0.5             -- the old car is taken for this share of its parts' value
M.SELL_PART = 0.4            -- spare parts sell for this share
M.RESALE = 0.85              -- a dealer never pays more than this share of what you paid for a car and its parts
M.STARTER_MODEL = 'pigeon'   -- the cheapest config of this model is the starter car
M.CAR_LIMIT = 3              -- owned cars you can keep before choosing a home (a home sets its own capacity)
-- A car for sale never costs less than this (CZK). A cheap, worn listing with faults, or a tiny value, could round to 0
-- (Jan, 2026-11-29: a car cost 0 €).
M.MIN_CAR_PRICE = 250
-- A config whose BeamNG value is below this is not for sale: stock cars are worth thousands, so it is a mod's
-- placeholder (Value 1, 10 ...) and any price from it would be a guess.
M.MIN_CAR_VALUE = 100
local STARTER_KM, STARTER_CONDITION = 170000, 0.27
local WEAR_VERSION = 2

-- Prices follow what deliveries pay. M.scale(income) sets every price from a courier's pay for an hour of play
-- (M.courierIncome: cargoEarth/food's pay rules for a typical order); the targets are in hours of deliveries.
M.VALUE_PER_HOUR = 2000      -- an hour of deliveries buys this much BeamNG value (a 10 000 car: 5 hours)
M.REPAIR_SHARE = 0.11        -- a repair: this share of the value rate per unit of the game's damage (2026-11-22, Jan: was 0.18;
                             -- Earth's road bugs make repairs a steady cost)
M.START_HOURS = 1.5          -- money at the start of a career
M.MIN_PART_HOURS = 0.02      -- the cheapest part (about a minute of deliveries)
M.REPAIR_CAP = 0.5           -- a repair never costs more than this share of the car's parts value (a wreck is a write-off)
M.PRICE_V = 2                -- prices' version in saves (1: the first fixed prices)

local haul = require('cargoEarth/haul')
local faults = require('cargoEarth/faults')
local function round5(x) return math.floor(x / 5 + 0.5) * 5 end

-- A config's BeamNG value when it can be sold, else nil (no value, or a mod's placeholder).
function M.configValue(c)
  local value = c and tonumber(c.value)
  if value and value >= M.MIN_CAR_VALUE then return value end
end
local function carPrice(x) return math.max(M.MIN_CAR_PRICE, round5(x)) end

-- CZK a courier makes in an hour: a typical order (3 km straight from the restaurant, 1.5 km ride to it), a tip for
-- a fairly quick delivery, 30 km/h in town and 4 minutes of stops and waiting per order.
function M.courierIncome(food)
  local road, ride = 3 * food.ROAD_FACTOR, 1.5 * food.ROAD_FACTOR
  local pay = food.pay(road)
  local tip = pay * food.TIP_MAX * 0.4
  local minutes = (road + ride) / 30 * 60 + 4
  return (pay + tip) * 60 / minutes
end

function M.scale(income)
  M.INCOME_PER_HOUR = income
  M.PRICE_PER_VALUE = income / M.VALUE_PER_HOUR             -- CZK per unit of a part's or car's BeamNG value
  M.REPAIR_PER_DAMAGE = M.PRICE_PER_VALUE * M.REPAIR_SHARE   -- repair price: CZK per unit of the game's damage
  M.START_MONEY = math.floor(income * M.START_HOURS / 50 + 0.5) * 50
  M.MIN_PART_PRICE = math.max(5, round5(income * M.MIN_PART_HOURS))
end
do
  local ok, food = pcall(require, 'cargoEarth/food')
  M.scale(ok and type(food) == 'table' and food.pay and M.courierIncome(food) or 430)
end

-- A price in hours of deliveries (for the phone)
function M.hours(price)
  return math.floor((tonumber(price) or 0) / M.INCOME_PER_HOUR * 10 + 0.5) / 10
end

M.DEBT_SHARE = 0.5           -- with a debt, this share of each delivery's pay goes to it
M.FIX_WINDOW_S = 6           -- after our own repair / respawn, a drop in damage within this time is not a free repair

-- the clock for FIX_WINDOW_S (core sets the game's)
M.clock = os.clock

-- Only drivable road vehicles are sold (the game's config list also has props: barrels, mattresses, signs...).
M.CAR_TYPES = { car = true, truck = true }
function M.isCar(c)
  local t = type(c.type) == 'string' and c.type:lower() or nil
  return t ~= nil and M.CAR_TYPES[t] == true
end

function M.new()
  return { started = false, car = nil, repair = 0, debt = 0, lastDamage = 0, inventory = {}, spent = 0, priceV = M.PRICE_V }
end

function M.partPrice(value) return math.max(M.MIN_PART_PRICE, round5((tonumber(value) or 0) * M.PRICE_PER_VALUE)) end

------------------------------------------------------------------------------------------ slots of the car

local function parentPath(path)
  return path:match('^(.*/)[^/]+/$')
end
M.parentPath = parentPath

local function slotId(path) return path:match('([^/]+)/$') end
M.slotId = slotId

local function info(G, ioCtx, name)
  if type(name) ~= 'string' or name == '' then return nil end
  local p = G.part(ioCtx, name)
  local i = type(p) == 'table' and type(p.information) == 'table' and p.information or {}
  return { part = name, name = type(i.name) == 'string' and i.name or name, value = tonumber(i.value) or 0, jbeam = p }
end

-- the definition of slot `id` among a part's child slots (slots2 by name, old slots by type)
local function slotDef(part, id)
  if not part then return nil end
  for _, d in pairs(part.slots2 or part.slots or {}) do
    if type(d) == 'table' and (d.name == id or (d.name == nil and d.type == id) or d[1] == id) then return d end
  end
end

local function vehicleSlot(G, v, path)
  local parent = parentPath(path)
  if not parent then return nil end
  local part = v.slotPartMap[parent]
  if not part and parent == '/' then part = v.tree and v.tree.chosenPartName end
  return part and part ~= '' and slotDef(G.part(v.ioCtx, part), slotId(path))
end

-- Every slot of the player's car with what's in it and what fits: { path, id, title, installed (info or nil),
-- options = { { part, name, value, price, owned } }, canEmpty }, sorted by title. nil, why when no car.
function M.slots(G, g)
  local v = G.vehicle()
  if not v or type(v.slotPartMap) ~= 'table' then return nil, 'No car' end
  local out = {}
  for path, partName in pairs(v.slotPartMap) do
    local def = vehicleSlot(G, v, path)
    if def then
      local opts = {}
      for _, name in ipairs(G.compatible(v.ioCtx, def) or {}) do
        if name ~= partName then
          local o = info(G, v.ioCtx, name)
          if o then
            opts[#opts + 1] = { part = name, name = o.name, value = o.value, price = M.partPrice(o.value),
              owned = (g.inventory[name] or 0) > 0 }
          end
        end
      end
      table.sort(opts, function(a, b) if a.price ~= b.price then return a.price < b.price end return a.name < b.name end)
      local inst = info(G, v.ioCtx, partName)
      if #opts > 0 or inst then
        out[#out + 1] = { path = path, id = slotId(path), title = def.description or def[3] or slotId(path),
          installed = inst and { part = inst.part, name = inst.name, value = inst.value } or nil, options = opts,
          canEmpty = def.coreSlot ~= true and inst ~= nil }
      end
    end
  end
  table.sort(out, function(a, b) if a.title ~= b.title then return a.title < b.title end return a.path < b.path end)
  return out
end

-- The car's worth: its installed parts, in CZK.
local function valueOf(G, v)
  if not v or not G.part or type(v.slotPartMap) ~= 'table' then return 0 end
  local sum = 0
  for _, name in pairs(v.slotPartMap) do
    local i = info(G, v.ioCtx, name)
    if i then sum = sum + i.value end
  end
  return round5(sum * M.PRICE_PER_VALUE * M.kindFactor(haul.carrier(v)))
end
function M.carValue(G) return valueOf(G, G.vehicle()) end

-- Remembers what the car you drive is worth (g.car.value, CZK), which caps its repairs. Needs the game's car.
function M.noteValue(G, g, vehicle)
  if not g.car then return end
  local value = valueOf(G, vehicle or G.vehicle())
  if value > 0 then
    g.car.value = value
    if g.car.paid and not g.car.boughtValue then g.car.boughtValue = value end
  end
end

-- Share of a part's price that the car's own parts were bought at (nil: not known, e.g. the starter or an older save).
-- A cheap worn-out listing can't be stripped and its parts sold for more than the car cost.
function M.ownShare(car)
  local paid, worth = car and tonumber(car.paid), car and tonumber(car.boughtValue)
  if paid and worth and worth > 0 then return math.min(1, paid / worth) end
end

-- The most a repair of the current car can cost, or nil while its value is not known.
function M.repairCap(g)
  local value = g.car and tonumber(g.car.value)
  if value and value > 0 then return round5(value * M.REPAIR_CAP) end
end

-- Puts `partName` ('' = nothing) in the slot at `path` of a parts tree; true when the slot was found.
function M.setInTree(tree, path, partName)
  local node = tree
  for id in path:gmatch('[^/]+') do
    node = node and node.children and node.children[id]
  end
  if not node then return false end
  node.chosenPartName = partName
  node.partPath = partName ~= '' and (path .. partName) or nil
  return true
end

-- A courier's car carries food in BeamNG's own cargo containers. The starter comes with the cheapest parcel box its
-- slots take: { path, part, name } or nil when this car fits none (then the invisible starter bag stands in).
local function isParcelBox(name)
  local n = name:lower()
  return n:find('cargo', 1, true) and n:find('box', 1, true) and not n:find('aggregate', 1, true)
    and not n:find('tank', 1, true) and not n:find('fluid', 1, true)
end

function M.planBox(G, v)
  if type(v.slotPartMap) ~= 'table' then return nil end
  for _, partName in pairs(v.slotPartMap) do
    if type(partName) == 'string' and partName ~= '' and isParcelBox(partName) then return nil end   -- already fitted
  end
  local best
  for path in pairs(v.slotPartMap) do
    local def = vehicleSlot(G, v, path)
    for _, name in ipairs(def and G.compatible(v.ioCtx, def) or {}) do
      if isParcelBox(name) then
        local i = info(G, v.ioCtx, name)
        if i and (not best or i.value < best.value or (i.value == best.value and name < best.part)) then
          best = { path = path, part = name, name = i.name, value = i.value }
        end
      end
    end
  end
  return best
end
M.isParcelBox = isParcelBox

-- The path of the slot on the car `v` that takes the part `partName` (empty or not), or nil.
-- The game's slot map lists only filled slots, so the parts tree (which has every slot, empty ones too) is walked as
-- well: a slot matches when the game lists the part as suitable for it, or when its id is the part's slot type.
function M.slotFor(G, v, partName)
  for path in pairs(type(v.slotPartMap) == 'table' and v.slotPartMap or {}) do
    local def = vehicleSlot(G, v, path)
    for _, name in ipairs(def and G.compatible(v.ioCtx, def) or {}) do
      if name == partName then return path end
    end
  end
  local p = G.part and G.part(v.ioCtx, partName)
  local slotType = type(p) == 'table' and p.slotType or nil
  local function walk(node, path)
    for id, child in pairs(type(node) == 'table' and type(node.children) == 'table' and node.children or {}) do
      local here = path .. id .. '/'
      for _, name in ipairs(type(child) == 'table' and type(child.suitablePartNames) == 'table' and child.suitablePartNames or {}) do
        if name == partName then return here end
      end
      if slotType and id == slotType then return here end
      local deeper = walk(child, here)
      if deeper then return deeper end
    end
  end
  return walk(v.tree, '/')
end

------------------------------------------------------------------------------------------ actions

M.FREE_PART = 'cargo_earth_phone_auto' -- the phone on the dashboard (cargoEarth/dash.lua)

-- Quote the complete difference after BeamNG has resolved the slots and any dependent parts.
-- Matching parts can move between slots without being bought again.
-- salvage: { [part] = { n, f } } spares taken off discounted work vehicles (WORK_PRICE): they sell at that share
-- too, so buying a cheap truck and stripping it can't pay more than the truck cost.
-- paid: { [part] = count } parts on this car that were paid at the full price (bought here or fitted from full-price
-- spares): taking them off again gives full-price spares, not salvage. onSalvage: { [part] = { n, f } } salvage spares
-- fitted to this car: they keep their discount when taken off again.
-- ownShare: M.ownShare of the car (its own parts taken off sell at that share as well).
-- A part's value in CZK without the shop's rounding or minimum: the same measure as a car's value (valueOf), so
-- the car's own parts taken off can never add up to more than it cost.
local function rawPrice(value) return (tonumber(value) or 0) * M.PRICE_PER_VALUE end

-- The engine and gearbox slots: a new part there is a new engine or gearbox (its wear starts again, cargoEarth/upkeep).
-- By the slot's id, the game's naming: '<model>_engine', '<model>_transmission'.
function M.wearKind(path)
  local id = type(path) == 'string' and path:match('([^/]+)/?$') or nil
  if not id then return nil end
  if id:match('_engine$') then return 'engine' end
  if id:match('_transmission$') then return 'gearbox' end
  return nil
end

-- Engine and gearbox swaps of a parts preview: { { kind, old, new } } by slot (before and now: slot -> part). old or
-- new is nil when the slot was or is left empty (or is gone): a part only taken off still keeps its wear (Codex).
function M.wearSwaps(before, now)
  local out, seen = {}, {}
  local function name(p) return type(p) == 'string' and p ~= '' and p or nil end
  local function look(path)
    if seen[path] then return end
    seen[path] = true
    local kind = M.wearKind(path)
    local was, part = name((before or {})[path]), name((now or {})[path])
    if kind and was ~= part then out[#out + 1] = { kind = kind, old = was, new = part, path = path } end
  end
  for path in pairs(now or {}) do look(path) end
  for path in pairs(before or {}) do look(path) end
  table.sort(out, function(a, b) return a.kind == b.kind and a.path < b.path or a.kind < b.kind end)
  return out
end

-- floors: { engine = CZK, gearbox = CZK } the least a NEW engine or gearbox part costs (Jan: buying one must not be
-- cheaper than the rebuild it replaces; core passes them from cargoEarth/upkeep).
function M.partsQuote(G, inventory, before, vehicle, salvage, paid, onSalvage, ownShare, floors)
  if type(before) ~= 'table' or not vehicle or type(vehicle.slotPartMap) ~= 'table' then
    return nil, 'Waiting for the vehicle parts to load.'
  end
  local floorOf = {}
  for _, w in ipairs(M.wearSwaps(before, vehicle.slotPartMap)) do
    local f = floors and tonumber(floors[w.kind])
    if f and w.new then floorOf[w.new] = math.max(floorOf[w.new] or 0, f) end
  end
  local function priceOf(part, value) return math.max(M.partPrice(value), floorOf[part] or 0) end
  local delta, spares, items, total, invest = {}, {}, {}, 0, 0
  for part, count in pairs(inventory or {}) do spares[part] = count end
  local cheap, factor = {}, M.kindFactor(haul.carrier(vehicle))
  if tonumber(ownShare) then factor = factor * math.max(0, math.min(1, ownShare)) end
  for part, row in pairs(salvage or {}) do cheap[part] = { n = row.n, f = row.f } end
  local full, onCar = {}, {}
  for part, n in pairs(paid or {}) do full[part] = n end
  for part, row in pairs(onSalvage or {}) do onCar[part] = { n = row.n, f = row.f } end
  for _, part in pairs(before) do
    if part == M.FREE_PART then -- the dash phone comes and goes with Settings: never bought
    elseif type(part) == 'string' and part ~= '' then delta[part] = (delta[part] or 0) - 1
    elseif part ~= '' and part ~= false then return nil, 'The saved parts list is unavailable. Discard the preview and try again.' end
  end
  for _, part in pairs(vehicle.slotPartMap) do
    if part == M.FREE_PART then
    elseif type(part) == 'string' and part ~= '' then delta[part] = (delta[part] or 0) + 1
    elseif part ~= '' and part ~= false then return nil, 'Waiting for BeamNG to resolve the selected parts.' end
  end
  for part, count in pairs(delta) do
    if count ~= 0 then
      local detail = info(G, vehicle.ioCtx, part)
      local owned = math.min(math.max(0, count), spares[part] or 0)
      local added, removed = math.max(0, count - owned), math.max(0, -count)
      if added > 0 and not detail.jbeam then return nil, 'Could not price ' .. part end
      local cost = added > 0 and added * priceOf(part, detail.value) or 0
      local pre = spares[part] or 0
      local left = pre + removed - owned
      spares[part] = left > 0 and left or nil
      local row = cheap[part] or { n = 0, f = 1 }
      local fitted = onCar[part] or { n = 0, f = 1 }
      local function addCheap(t, n, f)
        if n > 0 then t.n, t.f = t.n + n, math.min(t.f or 1, f or 1) end
      end
      if count > 0 then
        -- fitted spares: the full-price ones go first; a salvage spare keeps its discount on this car
        local fitFull = math.min(owned, math.max(0, pre - row.n))
        local fitCheap = owned - fitFull
        full[part] = (full[part] or 0) + added + fitFull
        invest = invest + priceOf(part, detail.value) * (added + fitFull)
        if fitCheap > 0 then
          invest = invest + rawPrice(detail.value) * fitCheap * (row.f or 1)
          addCheap(fitted, fitCheap, row.f) row.n = row.n - fitCheap
        end
      elseif removed > 0 then
        -- taken off: salvage fitted earlier first, then parts paid in full, then the car's own parts
        local k1 = math.min(removed, fitted.n)
        if k1 > 0 then
          invest = invest - rawPrice(detail.value) * k1 * (fitted.f or 1)
          fitted.n = fitted.n - k1 addCheap(row, k1, fitted.f)
        end
        local k2 = math.min(removed - k1, full[part] or 0)
        full[part] = (full[part] or 0) - k2
        invest = invest - M.partPrice(detail.value) * k2
        -- the car's own parts: their share of the purchase comes off too, so refitting them adds nothing new (Codex)
        invest = invest - rawPrice(detail.value) * (removed - k1 - k2) * factor
        if factor < 1 then addCheap(row, removed - k1 - k2, factor) end
      end
      if full[part] and full[part] <= 0 then full[part] = nil end
      row.n = math.min(row.n, math.max(0, left))
      cheap[part] = row.n > 0 and row or nil
      onCar[part] = fitted.n > 0 and fitted or nil
      items[#items + 1] = { part = part, name = detail.name, buy = added, fit = owned, keep = removed, cost = cost,
        new = floorOf[part] and added > 0 or nil }
      total = total + cost
    end
  end
  table.sort(items, function(a, b) return a.name == b.name and a.part < b.part or a.name < b.name end)
  -- invest: what the parts put on (bought or fitted from spares) less those taken off are worth at their price
  -- (the car's own parts at the share they were bought at); it moves the car's resale cap (car.partsPaid)
  return { items = items, cost = total, invest = invest, inventory = spares, salvage = next(cheap) and cheap or nil, paid = next(full) and full or nil,
    fittedSalvage = next(onCar) and onCar or nil }
end

-- Share of a spare part's value it sells for: salvage from a discounted work vehicle sells at that discount.
local function sellShare(g, part)
  local row = g.salvage and g.salvage[part]
  return M.SELL_PART * (row and (row.n or 0) > 0 and tonumber(row.f) or 1)
end

-- Spare parts: { { part, name, count, price (to sell) } }
function M.spares(G, g)
  local v = G.vehicle()
  local out = {}
  for name, n in pairs(g.inventory) do
    local i = v and info(G, v.ioCtx, name)
    local value = i and i.value or 0
    out[#out + 1] = { part = name, name = i and i.name or name, count = n, price = round5(value * M.PRICE_PER_VALUE * sellShare(g, name)) }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

function M.sell(G, g, career, partName)
  if (g.inventory[partName] or 0) <= 0 then return false, 'Not in the spare parts' end
  local v = G.vehicle()
  local i = v and info(G, v.ioCtx, partName)
  local price = round5((i and i.value or 0) * M.PRICE_PER_VALUE * sellShare(g, partName))
  local row = g.salvage and g.salvage[partName]
  if row and (row.n or 0) > 0 then
    row.n = row.n - 1
    if row.n <= 0 then g.salvage[partName] = nil end
    if not next(g.salvage) then g.salvage = nil end
  end
  g.inventory[partName] = g.inventory[partName] - 1
  if g.inventory[partName] <= 0 then g.inventory[partName] = nil end
  -- a sold engine or gearbox takes its kept wear along (the least worn goes, so a refit never comes out better)
  local worn = g.spareWear and g.spareWear[partName]
  if worn then
    table.sort(worn, function(a, b)
      local sa, sb = 0, 0
      for _, v in pairs(a) do sa = sa + (tonumber(v) or 0) end
      for _, v in pairs(b) do sb = sb + (tonumber(v) or 0) end
      return sa > sb
    end)
    while #worn > (g.inventory[partName] or 0) do table.remove(worn) end
    if #worn == 0 then g.spareWear[partName] = nil end
  end
  career.money = (career.money or 0) + price
  return true, string.format('Sold %s (+%d CZK)', i and i.name or partName, price), price
end

-- Damage. The repair price follows the game's damage number. When that number drops without us fixing the car (the
-- pause menu's repair or reset, a respawn), the car was repaired for free: its price becomes debt.
-- Returns 'hit', grow in CZK, grow in damage | 'debt', amount | nil.
function M.expectFix(g) g.fixUntil = M.clock() + M.FIX_WINDOW_S end

function M.trackDamage(g, damage)
  damage = tonumber(damage)
  if not damage then return nil end
  local last = g.lastDamage or 0
  g.lastDamage = damage
  local before = g.repair or 0
  local baseline = g.damageBaseline
  if baseline and baseline.damage > 0 then
    g.repair = damage < baseline.damage and round5(baseline.bill * math.max(0, damage) / baseline.damage)
      or baseline.bill + round5((damage - baseline.damage) * M.REPAIR_PER_DAMAGE)
  else
    g.repair = (g.carriedRepair or 0) + round5(math.max(0, damage) * M.REPAIR_PER_DAMAGE)
  end
  local cap = M.repairCap(g)
  if cap and g.repair > cap then g.repair = cap end
  if damage > last then return 'hit', g.repair - before, damage - last end
  if damage < last then
    local ours = g.fixUntil and M.clock() <= g.fixUntil
    g.fixUntil = nil
    local freed = before - g.repair
    if not ours and freed > 0 then
      -- an insured crash: the insurer still pays its share, only the rest becomes debt
      local insurance = require('cargoEarth/insurance')
      local paid = insurance.quote(g.car, before, freed)
      insurance.claim(g, g.car, freed / before, paid, nil, 'Car fixed in the game menu')
      if g.car and (g.repair or 0) <= 0 then g.car.insWreck = nil end   -- fully fixed: no longer a write-off
      if freed - paid > 0 then
        M.addDebt(g, freed - paid, 'repair', 'Car fixed without paying (game menu repair, reset or respawn)'
          .. (paid > 0 and string.format(', insurance paid %d', paid) or ''))
      end
      return 'debt', freed - paid, paid
    end
  end
  require('cargoEarth/insurance').clamp(g.car, g.repair)
  return nil
end

-- factor: share of the bill actually charged (a firm's workshop at the headquarters), 1 when omitted.
-- What the insurer would pay of the repair now (0 without cover). Same factor as repairCar.
function M.repairInsured(g, factor)
  local bill = g.repair or 0
  local cost = round5(bill * math.max(0, math.min(1, tonumber(factor) or 1)))
  return require('cargoEarth/insurance').quote(g.car, bill, cost), cost
end

-- insure: claim the covered part from the insurance (raises the premium); false pays it all yourself.
-- now: play seconds (the claim-free week restarts). Returns ok, message, what you paid, what the insurer paid.
function M.repairCar(G, g, career, factor, insure, now)
  if (g.repair or 0) <= 0 then return false, 'Nothing to repair' end
  local payout, cost = M.repairInsured(g, factor)
  if not insure then payout = 0 end
  local own = cost - payout
  if (career.money or 0) < own then return false, string.format('Not enough money (%d CZK)', own) end
  M.expectFix(g)
  local ok, err = pcall(G.repair)
  if not ok then g.fixUntil = nil return false, 'Repair failed: ' .. tostring(err) end
  career.money = career.money - own
  local insurance = require('cargoEarth/insurance')
  insurance.claim(g, g.car, 1, payout, now, 'Repair')
  if g.car then g.car.insCover, g.car.insWreck = 0, nil end
  require('cargoEarth/damage').clear(g.car)
  g.damageBaseline, g.restoringDamage = nil, nil
  g.repair, g.carriedRepair = 0, nil
  g.spent = (g.spent or 0) + own
  if payout > 0 then
    return true, string.format('Repaired: insurance paid %d CZK, you paid %d CZK', payout, own), own, payout
  end
  return true, string.format('Repaired (-%d CZK)', own), own, 0
end

-- A crash repair of part of the bill (cargoEarth/repairs: "Make it drivable", a crash puncture): cost CZK at this
-- workshop, `left` CZK of the bill stays owed afterwards. The insurer pays its share of the cost (insure), the rest
-- comes from the wallet. The car itself is mended by core. Returns ok, message, own, payout.
function M.chargeRepair(g, career, cost, left, insure, now, what)
  cost = round5(math.max(0, tonumber(cost) or 0))
  local bill = math.max(0, g.repair or 0)
  local insurance = require('cargoEarth/insurance')
  local payout = insure and bill > 0 and insurance.quote(g.car, bill, math.min(cost, math.max(0, bill - math.max(0, left or 0)))) or 0
  local own = cost - payout
  if (career.money or 0) < own then return false, string.format('Not enough money (%d CZK)', own) end
  career.money = (career.money or 0) - own
  local share = bill > 0 and math.min(1, math.max(0, (bill - math.max(0, left or 0)) / bill)) or 1
  insurance.claim(g, g.car, share, payout, now, what or 'Repair')
  g.spent = (g.spent or 0) + own
  return true, nil, own, payout
end

-- Unstuck (Jan, 2026-11-22): Earth's roads have bugs (bridge ends held at ground, steps between tiles) that wreck or
-- trap a car through no fault of the driver. The phone's Unstuck button repairs the car in place for free (your own,
-- or a company vehicle: core then takes the damage off the contract too): the repairs owed are dropped, but a load
-- damaged in the crash stays damaged. At most once per UNSTUCK_S of play,
-- and only standing still, so it is a way out, not free repairs while driving. now: os.time() (saved with the career).
M.UNSTUCK_S = 300
M.UNSTUCK_SPEED = 1.5   -- m/s
-- nil when it can be used now, else why not and the seconds left (0 when time is not the reason).
-- last: os.time() of the last use (core keeps it on the career: the garage is swapped for company work)
function M.unstuckBlock(G, g, now, speed, last)
  if not g.started or not g.car then return 'No career car yet', 0 end
  if not M.inOwnCar(G, g) then return 'Get in your car first', 0 end
  local left = math.ceil((last or g.unstuckAt or -math.huge) + M.UNSTUCK_S - (now or 0))
  if left > M.UNSTUCK_S then left = 0 end   -- the clock went back
  if left > 0 then return string.format('Unstuck again in %d min', math.ceil(left / 60)), left end
  if (speed or 0) > M.UNSTUCK_SPEED then return 'Stop the car first', 0 end
end
function M.unstuck(G, g, now, speed, last)
  local why = M.unstuckBlock(G, g, now, speed, last)
  if why then return false, why end
  M.expectFix(g)
  local ok, err = pcall(G.repair)
  if not ok then g.fixUntil = nil return false, 'Unstuck failed: ' .. tostring(err) end
  local saved = g.repair or 0
  g.car.insCover, g.car.insWreck = 0, nil
  require('cargoEarth/damage').clear(g.car)
  g.damageBaseline, g.restoringDamage = nil, nil
  g.repair, g.carriedRepair = 0, nil
  g.unstuckAt = now or 0
  local what = g.car.loaner and 'the company vehicle' or 'your car'
  return true, saved > 0 and string.format('Unstuck: %s is fixed for free (%d CZK of repairs waived)', what, saved)
    or string.format('Unstuck: %s is back in shape', what), saved
end

-- Pays as much of the debt as the money allows.
function M.payDebt(g, career)
  local d = g.debt or 0
  if d <= 0 then return false, 'No debt' end
  local pay = math.min(d, math.max(0, math.floor(career.money or 0)))
  if pay <= 0 then return false, 'No money to pay with' end
  career.money = career.money - pay
  M.reduceDebt(g, pay, 'paid', 'You paid')
  return true, g.debt > 0 and string.format('Paid %d CZK, %d CZK debt left', pay, g.debt) or string.format('Debt paid off (%d CZK)', pay), pay
end

-- The part of a delivery's earnings that goes to the debt. what: where the money came from (history line).
function M.takeForDebt(g, earned, what, share)
  local d = g.debt or 0
  if d <= 0 or earned <= 0 then return 0 end
  local take = math.min(d, math.floor(earned * (share or M.DEBT_SHARE) + 0.5))
  M.reduceDebt(g, take, 'earnings', what or 'From a delivery')
  return take
end

-- Debt ledger. g.debt stays the one number everything checks; next to it:
--   g.debtParts: the charges still open, oldest first { kind, what, left, at } (payments clear the oldest first)
--   g.debtLog:   what happened, newest first { kind, what, amount (+ added / - paid), left (debt after), at }
-- Older saves, the debug editor and save fixes can change g.debt alone: debtSync makes the parts match it again.
M.DEBT_KINDS = {
  repair = 'Free repairs', fine = 'Speed camera fines', insurance = 'Insurance premiums', fuel = 'Fuel', roadside = 'Roadside help',
  earlier = 'Before charges were listed',
}
M.DEBT_LOG_MAX, M.DEBT_PARTS_MAX = 30, 40

local function debtWhen() return os.date('%Y-%m-%d %H:%M') end

function M.debtSync(g)
  local d = math.max(0, tonumber(g.debt) or 0)
  local parts = type(g.debtParts) == 'table' and g.debtParts or {}
  local kept, sum = {}, 0
  for _, p in ipairs(parts) do
    if type(p) == 'table' and (tonumber(p.left) or 0) > 0 then
      p.left = tonumber(p.left)
      kept[#kept + 1] = p
      sum = sum + p.left
    end
  end
  if sum < d then
    table.insert(kept, 1, { kind = 'earlier', what = 'Debt from before charges were listed', left = d - sum })
  else
    local over = sum - d
    while over > 0 and #kept > 0 do
      local p = kept[1]
      local cut = math.min(over, p.left)
      p.left, over = p.left - cut, over - cut
      if p.left <= 0 then table.remove(kept, 1) end
    end
  end
  g.debtParts = #kept > 0 and kept or nil
  if g.debtLog ~= nil and type(g.debtLog) ~= 'table' then g.debtLog = nil end
end

local function debtNote(g, kind, what, amount)
  g.debtLog = type(g.debtLog) == 'table' and g.debtLog or {}
  table.insert(g.debtLog, 1, { kind = kind, what = what, amount = amount, left = g.debt or 0, at = debtWhen() })
  while #g.debtLog > M.DEBT_LOG_MAX do table.remove(g.debtLog) end
end

-- kind: a key of DEBT_KINDS; what: one line on what happened.
function M.addDebt(g, amount, kind, what)
  amount = tonumber(amount) or 0
  if amount <= 0 then return 0 end
  M.debtSync(g)
  g.debt = (g.debt or 0) + amount
  g.debtParts = g.debtParts or {}
  local parts = g.debtParts
  parts[#parts + 1] = { kind = M.DEBT_KINDS[kind] and kind or 'earlier', what = what, left = amount, at = debtWhen() }
  while #parts > M.DEBT_PARTS_MAX do   -- many small charges: the two oldest become one line
    local a = table.remove(parts, 1)
    parts[1].left = parts[1].left + a.left
    if a.kind ~= parts[1].kind then parts[1].kind, parts[1].what = 'earlier', 'Older charges' end
  end
  debtNote(g, kind, what, amount)
  return amount
end

-- how: 'paid' | 'earnings' | 'refund'. Returns what was taken off.
function M.reduceDebt(g, amount, how, what)
  M.debtSync(g)
  amount = math.min(tonumber(amount) or 0, g.debt or 0)
  if amount <= 0 then return 0 end
  g.debt = (g.debt or 0) - amount
  M.debtSync(g)
  debtNote(g, how, what, -amount)
  return amount
end

-- Takes back a charge that should not have happened (a refuel that failed): the newest charges of that kind are
-- removed, not the oldest debt. Returns what was taken off.
function M.cancelDebt(g, amount, kind, what)
  M.debtSync(g)
  amount = math.min(tonumber(amount) or 0, g.debt or 0)
  if amount <= 0 then return 0 end
  local parts, left = g.debtParts or {}, amount
  for i = #parts, 1, -1 do
    if left <= 0 then break end
    if parts[i].kind == kind then
      local cut = math.min(left, parts[i].left)
      parts[i].left, left = parts[i].left - cut, left - cut
      if parts[i].left <= 0 then table.remove(parts, i) end
    end
  end
  g.debt = (g.debt or 0) - amount
  M.debtSync(g)
  debtNote(g, 'refund', what, -amount)
  return amount
end

-- For the Menu: { total, share, sources = { { kind, label, amount, count } } biggest first, open = charges, log }
function M.debtInfo(g)
  M.debtSync(g)
  local by, sources, open = {}, {}, {}
  for _, p in ipairs(g.debtParts or {}) do
    local s = by[p.kind]
    if not s then
      s = { kind = p.kind, label = M.DEBT_KINDS[p.kind] or M.DEBT_KINDS.earlier, amount = 0, count = 0 }
      by[p.kind] = s
      sources[#sources + 1] = s
    end
    s.amount, s.count = s.amount + p.left, s.count + 1
    open[#open + 1] = { kind = p.kind, what = p.what, left = p.left, at = p.at }
  end
  table.sort(sources, function(a, b) return a.amount > b.amount end)
  local log = {}
  for i, e in ipairs(type(g.debtLog) == 'table' and g.debtLog or {}) do
    if i > 15 then break end
    log[i] = { kind = e.kind, what = e.what, amount = e.amount, left = e.left, at = e.at }
  end
  return { total = g.debt or 0, share = M.DEBT_SHARE, sources = sources, open = open, log = log }
end

------------------------------------------------------------------------------------------ cars

-- Used cars for sale: { { model, key, name, brand, price } }, cheapest first. filter: text in the name / brand.
function M.dealer(G, filter, limit)
  local out = {}
  filter = filter and filter ~= '' and filter:lower() or nil
  for _, c in ipairs(G.configs() or {}) do
    local value = M.configValue(c)
    if value and M.isCar(c) then
      local label = ((c.brand and (c.brand .. ' ') or '') .. (c.name or c.key or '?'))
      if not filter or label:lower():find(filter, 1, true) then
        out[#out + 1] = { model = c.model, key = c.key, name = label, price = carPrice(value * M.PRICE_PER_VALUE * M.USED_CAR) }
      end
    end
  end
  table.sort(out, function(a, b) if a.price ~= b.price then return a.price < b.price end return a.name < b.name end)
  if limit then while #out > limit do table.remove(out) end end
  return out
end

-- Buy a used car, trading in the one you have (its parts; spare parts are kept). Returns ok, message.
-- What a dealer pays for your car: its parts' worth, less for the kilometres on it.
function M.carWorth(G, g)
  if not g.car or g.car.standIn then return 0 end
  local km = g.car.km or 0
  return round5(M.carValue(G) * (1 - math.min(0.5, km / 300000)))
end

-- Dealer credit for a trade-in or direct sale. Mileage consumes up to 25 percentage points of
-- installed value at the market's mean mileage. Repairs share the same floor.
function M.tradeInQuote(G, g)
  if not g.car or g.car.standIn or g.car.loaner then return 0, 0 end
  local value = M.carValue(G)
  if value <= 0 then value = tonumber(g.car.value) or 0 end
  local fraction = math.min(1, math.max(0, g.car.km or 0) / 80000)
  local floor = math.ceil(value * 0.25 / 5) * 5
  local gross = math.max(floor, round5(value * (M.TRADE_IN - 0.25 * fraction)))
  -- The listing price and the parts' worth come from different BeamNG numbers (a config's value, its parts' values)
  -- and a worn listing is cheap, so the formula alone could pay more than the car cost (Jan, 2026-11-22: bought for
  -- 1 000, sold for 3 000). What you paid for the car and its parts caps it.
  local paid = tonumber(g.car.paid)
  if paid then
    -- partsPaid can be negative: the car's own parts taken off and kept as spares
    local cap = math.max(0, math.floor((paid + (tonumber(g.car.partsPaid) or 0)) * M.RESALE / 5) * 5)
    floor, gross = math.min(floor, cap), math.min(gross, cap)
  end
  -- a misfiring engine or worn gearbox still to repair is taken off (the dealer would have to fix it)
  return math.max(floor, gross - (g.repair or 0) - faults.repairCost(g.car)), gross
end

local function captureCurrent(G, g)
  if not g.car or not M.inOwnCar(G, g) then return true end
  if not M.remember(G, g) then return false end
  local damage = G.damage and G.damage()
  if damage and damage > (g.lastDamage or 0) then M.trackDamage(g, damage) end
  return true
end

local function park(g, car)
  if not car.fleetId then
    g.carSequence = (g.carSequence or 0) + 1
    car.fleetId = g.carSequence
  end
  g.parked = g.parked or {}
  g.parked[#g.parked + 1] = car
end

M.park = park

-- A new vehicle bought for the firm: straight into a bay at the headquarters (nothing is spawned).
function M.buyForFirm(g, career, offer, limit)
  if (g.debt or 0) > 0 then return false, 'Pay your debt first.' end
  if M.ownedCount(g) >= limit then return false, 'Every bay is taken. Build more bays or sell a vehicle.' end
  if (career.money or 0) < offer.price then return false, string.format('Not enough money (%d CZK needed).', offer.price) end
  career.money = career.money - offer.price
  park(g, { model = offer.model, key = offer.key, name = offer.name, km = 0, condition = 1, firm = true,
    paid = offer.price })
  return true, string.format('%s bought for %d CZK. It is parked at the headquarters.', offer.name, offer.price), offer.price
end

-- The game's price for a new config (its value), or nil.
function M.newPrice(G, model, key)
  for _, c in ipairs(G.configs() or {}) do
    if c.model == model and c.key == key and M.configValue(c) then
      return carPrice(M.configValue(c) * M.PRICE_PER_VALUE * M.kindFactor(haul.configClass(c.model, c.bodyStyle, c.name)))
    end
  end
end

-- What a parked vehicle's repair costs before the workshop's share: damage, plus a breakdown you parked it with.
function M.parkedRepairCost(car)
  local broken = type(car.breakdown) == 'table' and tonumber(car.breakdown.cost) or 0
  return (car.parkedRepair or 0) + broken
end

-- Repairs a parked vehicle picked up (an accident or a breakdown), at the headquarters.
-- What the insurer pays of a parked car's repair (crash damage you had insured; never a breakdown).
function M.parkedInsured(car, factor)
  local bill = car.parkedRepair or 0
  return require('cargoEarth/insurance').quote(car, bill, round5(bill * (factor or 1)))
end

function M.repairParked(g, career, id, factor, now)
  local car = M.parkedCar(g, id)
  if not car then return false, 'That vehicle is not parked here.' end
  local cost = round5(M.parkedRepairCost(car) * (factor or 1))
  if cost <= 0 then return false, car.name .. ' needs no repair.' end
  local payout = M.parkedInsured(car, factor)
  cost = cost - payout
  if (career.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed).', cost) end
  career.money = career.money - cost
  require('cargoEarth/insurance').claim(g, car, 1, payout, now, 'Repair of ' .. tostring(car.name))
  car.insCover, car.insWreck = 0, nil
  require('cargoEarth/damage').clear(car)
  car.parkedRepair = 0
  if type(car.breakdown) == 'table' then
    if type(car.service) == 'table' and car.service[car.breakdown.id] then car.service[car.breakdown.id] = 0 end
    -- a mended tyre: its saved damage may still hold the flat, so core checks it when the car is driven again
    if car.breakdown.id == 'tyres' then car.tyreFixDue = true end
    car.breakdown = nil
  end
  if car.driver then car.driver.waiting = nil end
  if payout > 0 then
    return true, string.format('%s repaired: insurance paid %d CZK, you paid %d CZK.', car.name, payout, cost), cost
  end
  return true, string.format('%s repaired for %d CZK.', car.name, cost), cost
end

-- Owned cars: the one in use (not a loaner) and every parked one that isn't a loaner.
function M.ownedCount(g)
  local n = g.car and not g.car.loaner and 1 or 0
  for _, car in ipairs(g.parked or {}) do if not car.loaner then n = n + 1 end end
  return n
end

local function parkCurrent(g)
  if not g.car then return end
  g.car.parkedRepair = g.repair or 0
  park(g, g.car)
end

-- Older saves kept free freight loaners in My cars. Company vehicles now come only with a company contract,
-- so parked loaners go back (a loaner being driven stays until you switch to your own car).
function M.retireLoaners(g)
  g.freightLoaners = nil
  local kept = {}
  for _, car in ipairs(g.parked or {}) do if not car.loaner then kept[#kept + 1] = car end end
  if g.parked then g.parked = kept end
end

function M.parkedCar(g, id)
  if not id then return end
  for i, car in ipairs(g.parked or {}) do
    if car.fleetId == id then return car, i end
  end
end

function M.switchCar(G, g, id)
  if g.preview then return false, 'Leave the dealer preview first.' end
  if g.pendingUsed then return false, 'Wait for your car to finish loading its parts.' end
  local car, index = M.parkedCar(g, id)
  if not car then return false, 'That car is no longer parked.' end
  if car.driver then return false, 'Release the driver before using this car.' end
  if G.modelExists and G.modelExists(car.model) == false then
    return false, car.name .. ' is not installed. Put its vehicle mod back to drive it.'
  end
  if not captureCurrent(G, g) then return false, 'Could not save the current car configuration.' end
  local ok, err = pcall(G.spawn, car.model, car.key, M.savedConfig(car))
  if not ok then return false, 'Car not spawned: ' .. tostring(err) end
  table.remove(g.parked, index)
  if not (g.car and g.car.loaner) then parkCurrent(g) end   -- an old loaner goes back to its company
  g.car, g.repair, g.lastDamage, g.fixUntil = car, car.parkedRepair or 0, 0, nil
  -- a used car delivered (cargoEarth/usedsale): its missing parts are worked out now it is spawned
  if type(car.pendingUsed) == 'table' then g.pendingUsed, car.pendingUsed = car.pendingUsed, nil end
  g.damageBaseline, g.restoringDamage = nil, nil
  g.carriedRepair, car.parkedRepair = g.repair, nil
  return true, 'Now driving ' .. car.name .. '.'
end

-- A save whose car is a vehicle mod that is no longer installed (Jan, 2026-11-15): drive another owned car whose model
-- is there, or else a base Pigeon lent as a stand-in. The missing car stays in My cars, so it comes back when its mod
-- does. Changes only the save (the caller spawns g.car). Returns a note for the player, nil when nothing changed.
local function modelThere(G, model) return G.modelExists(model) == true end

function M.standInConfig(G)
  for _, c in ipairs(G.configs() or {}) do
    if c.model == M.STARTER_MODEL and c.key == 'base' then return c end
  end
  local s = M.starter(G)
  return s and s.model == M.STARTER_MODEL and s or nil
end

function M.fallbackCar(G, g)
  local car = g.car
  if not car or car.loaner or not G.modelExists or G.modelExists(car.model) ~= false then return nil end
  local gone = car.name or car.model or 'Your car'
  local pick, index
  for i, p in ipairs(g.parked or {}) do
    if not p.loaner and not p.driver and not p.standIn and modelThere(G, p.model) then pick, index = p, i break end
  end
  if not pick then
    for i, p in ipairs(g.parked or {}) do
      if p.standIn and not p.driver and modelThere(G, p.model) then pick, index = p, i break end
    end
  end
  if not pick then
    local s = M.standInConfig(G)
    if not s or not modelThere(G, s.model) then return nil end
    pick = { model = s.model, key = s.key, name = (s.brand and (s.brand .. ' ') or '') .. (s.name or s.key),
      km = 0, standIn = true, wearVersion = WEAR_VERSION }
  end
  if index then table.remove(g.parked, index) end
  if not car.loaner then parkCurrent(g) end   -- kept in My cars for when its mod is back
  g.car, g.repair, g.lastDamage, g.fixUntil, g.pendingUsed = pick, pick.parkedRepair or 0, 0, nil, nil
  g.damageBaseline, g.restoringDamage = nil, nil
  g.carriedRepair, pick.parkedRepair = g.repair, nil
  if pick.standIn then
    return string.format('%s is not installed (removed vehicle mod?). A %s stands in; %s stays in My cars.',
      gone, pick.name, gone)
  end
  return string.format('%s is not installed (removed vehicle mod?). Now driving %s; %s stays in My cars.',
    gone, pick.name, gone)
end

-- opts: tradeIn (CZK for a preview), noSpawn (the listing is already live), keepCar (park the current car)
function M.buyCar(G, g, career, offer, opts)
  opts = opts or {}
  if (g.debt or 0) > 0 then return false, 'Pay your debt first' end
  if g.pendingUsed then return false, 'Wait for your car to finish loading its parts' end
  if g.car and g.car.loaner and not opts.keepCar then return false, 'Keep the loaner when buying another vehicle.' end
  if g.car and not opts.keepCar and not opts.noSpawn and not M.inOwnCar(G, g) then
    return false, 'Get into your car before trading it in.'
  end
  if opts.keepCar then
    -- Without a home the same limit applies, or parked cars (and their drivers) could grow without end.
    local limit = require('cargoEarth/firm').capacity(career)
    if M.ownedCount(g) >= limit then return false, 'Your garage is full. Trade in a car or sell one first.' end
  end
  if opts.keepCar and not captureCurrent(G, g) then return false, 'Could not save the current car configuration.' end
  local tradeIn = not opts.keepCar and (opts.tradeIn or
    ((g.car and M.inOwnCar(G, g)) and M.tradeInQuote(G, g) or 0)) or 0
  local cost = offer.price - tradeIn
  if (career.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed)', cost) end
  M.expectFix(g)
  if not opts.noSpawn then
    local ok, err = pcall(G.spawn, offer.model, offer.key)
    if not ok then return false, 'Car not spawned: ' .. tostring(err) end
  end
  career.money = career.money - cost
  local kept = opts.keepCar and g.car
  if kept then parkCurrent(g) end
  g.car = { model = offer.model, key = offer.key, name = offer.name, parts = nil, km = offer.km or 0,
    condition = offer.condition or 1, paid = offer.price }
  g.damageBaseline, g.restoringDamage = nil, nil
  g.repair, g.lastDamage, g.preview, g.carriedRepair = 0, 0, nil, nil
  return true, string.format('Bought %s for %d CZK%s', offer.name, offer.price,
    kept and '. Previous car parked.' or tradeIn > 0 and string.format(' (%d CZK for the old car)', tradeIn) or ''), cost
end

-- Sell your car to a dealer (you must be in it). You are left without a car until you buy one.
function M.sellCar(G, g, career)
  if not g.car then return false, 'You have no car' end
  if g.car.loaner then return false, 'The loaner stays in your garage.' end
  if g.pendingUsed then return false, 'Wait for your car to finish loading its parts' end
  if not M.inOwnCar(G, g) then return false, 'Sit in your car to sell it' end
  local price = M.tradeInQuote(G, g)
  career.money = (career.money or 0) + price
  local name = g.car.name
  local damaged = (g.repair or 0) > 0
  g.carriedRepair = nil
  g.car, g.repair, g.lastDamage = nil, 0, 0
  return true, string.format('Sold %s for %d CZK%s.', name, price, damaged and ' (less the repairs)' or ''), price
end

------------------------------------------------------------------------------------------ the used-car market
-- A changing list of used cars: new ones appear while you play, old ones are sold to someone else. Each has its
-- kilometres and condition; the price follows the car's BeamNG value, its condition and a little luck.
M.MARKET_LIFE_MIN = { 15, 30 } -- a listing is gone after this many minutes of play
M.CHEAP_SHARE = 0.5            -- this share of random new listings comes from the cheapest third of its kind
M.MIN_PER_KIND = 8             -- every kind of vehicle (car, SUV, van, box truck, tractor) has at least this many listings
M.MARKET_V = 6                 -- v2: cars only, v3: prices from delivery pay, v4: each listing has its kind, v5: work price,
                               -- v6: work vehicles a quarter cheaper (2026-11-22)
-- Work vehicles cost this share of their BeamNG-value price (Jan, 2026-11-18: the first own truck took far too long to
-- afford and to pay back). Applies to the market, the firm's new vehicles and a vehicle's worth (trade-in, sale,
-- repair cap). Cars and SUVs keep their price: it follows food pay.
-- 2026-11-22 (Jan: the climb is grindy enough, and Earth's road bugs make repairs a steady cost): a quarter cheaper,
-- van 0.5 -> 0.375, box truck and tractor 0.35 -> 0.26.
M.WORK_PRICE = { van = 0.375, rigid = 0.26, semi = 0.26 }
local WORK_PRICE_V5 = { van = 0.5, rigid = 0.35, semi = 0.35 }   -- market v5 listings were priced with these
function M.kindFactor(kind) return M.WORK_PRICE[kind] or 1 end

-- The configs for sale by kind, cheapest first ({ car = {...}, suv = {...}, ... }). Built once per config list.
local pools = { src = nil }
local function kindPools(G)
  local src = G.configs() or {}
  if pools.src == src and pools.n == #src then return pools.byKind end
  local byKind = {}
  for _, c in ipairs(src) do
    local kind = M.configValue(c) and M.isCar(c) and haul.configClass(c.model, c.bodyStyle, c.name)
    if kind then
      byKind[kind] = byKind[kind] or {}
      table.insert(byKind[kind], c)
    end
  end
  for _, list in pairs(byKind) do
    table.sort(list, function(a, b)
      if tonumber(a.value) ~= tonumber(b.value) then return tonumber(a.value) < tonumber(b.value) end
      return (a.model .. a.key) < (b.model .. b.key)
    end)
  end
  pools.src, pools.n, pools.byKind = src, #src, byKind
  return byKind
end
M.kindPools = kindPools

-- The kind of a config already listed (saves from before v4 have none).
local function kindOf(G, model, key)
  for kind, list in pairs(kindPools(G)) do
    for _, c in ipairs(list) do if c.model == model and c.key == key then return kind end end
  end
end

-- Which third of its kind's prices a config is in: 1 cheap, 2 middle, 3 dear.
local function bandRange(n, band)
  local lo = math.floor((band - 1) * n / 3) + 1
  return lo, math.max(lo, math.floor(band * n / 3))
end
local function bandOf(list, i)
  for band = 1, 3 do
    local _, hi = bandRange(#list, band)
    if i <= hi then return band end
  end
  return 3
end

-- A new listing of `kind` (any kind when nil); band: 1-3 picks from that third of the kind's prices.
local function newListing(G, m, rnd, kind, band)
  local byKind = kindPools(G)
  if not kind then
    local kinds = {}
    for _, k in ipairs(haul.KIND_ORDER) do if byKind[k] then kinds[#kinds + 1] = k end end
    if #kinds == 0 then return nil end
    kind = kinds[math.floor(rnd() * #kinds) + 1] or kinds[1]
  end
  local list = byKind[kind]
  if not list or #list == 0 then return nil end
  local lo, hi = 1, #list
  if band then
    lo, hi = bandRange(#list, band)
  elseif rnd() < M.CHEAP_SHARE then
    hi = math.max(1, math.floor(#list / 3))
  end
  local idx = math.min(hi, lo + math.floor(rnd() * (hi - lo + 1)))
  local c = list[idx] or list[1]
  local km = math.floor(rnd() * rnd() * 320000 / 100) * 100          -- most cars have few km, some many
  local condition = math.max(0.15, math.min(1, 1 - km / 450000 - rnd() * 0.35))
  local price = carPrice(M.configValue(c) * M.PRICE_PER_VALUE * M.kindFactor(kind) * (0.3 + 0.55 * condition) * (0.88 + 0.24 * rnd()))
  m.seq = (m.seq or 0) + 1
  local l = { id = m.seq, model = c.model, key = c.key, name = (c.brand and (c.brand .. ' ') or '') .. (c.name or c.key),
    kind = kind, band = bandOf(list, idx),
    km = km, condition = math.floor(condition * 100 + 0.5) / 100, price = price,
    listedAt = m.t, gone = m.t + M.MARKET_LIFE_MIN[1] + rnd() * (M.MARKET_LIFE_MIN[2] - M.MARKET_LIFE_MIN[1]) }
  -- worn or faulty components (their own random numbers: the market's stay as they were), cheaper by their repair
  l.faults = faults.plan(l.condition, faults.seeded(m.seq * 7919 + km + idx), faults.electric(c.fuel))
  l.price = math.max(M.MIN_CAR_PRICE, faults.price(price, l))
  return l
end

-- A listing you set the route to (cargoEarth/usedsale): kept for you a while
local function visiting(m, l) return m.visit == l.id and (m.visitUntil or 0) > (m.t or 0) end

-- Eight slots per available category, with price variety and a protected test-drive selection.
local function topUp(G, g, rnd)
  local m, byKind = g.market, kindPools(G)
  local count, bands = {}, {}
  for _, l in ipairs(m.list) do
    local kind = l.kind
    if kind then
      count[kind] = (count[kind] or 0) + 1
      bands[kind] = bands[kind] or { 0, 0, 0 }
      if l.band then bands[kind][l.band] = bands[kind][l.band] + 1 end
    end
  end
  for i = #m.list, 1, -1 do
    local l = m.list[i]
    local pool = byKind[l.kind]
    local surplusBand = pool and #pool >= 3 and l.band and bands[l.kind][l.band] > math.ceil(M.MIN_PER_KIND / 3)
    if (not pool or count[l.kind] > M.MIN_PER_KIND or surplusBand) and not (g.preview and g.preview.id == l.id)
      and not visiting(m, l) then
      table.remove(m.list, i)
      if l.kind then
        count[l.kind] = count[l.kind] - 1
        if l.band then bands[l.kind][l.band] = bands[l.kind][l.band] - 1 end
      end
    end
  end
  for _, kind in ipairs(haul.KIND_ORDER) do
    local list = byKind[kind]
    if list and #list > 0 then
      local b = bands[kind] or { 0, 0, 0 }
      for _ = (count[kind] or 0) + 1, M.MIN_PER_KIND do
        local band = 1
        for i = 2, 3 do if b[i] < b[band] then band = i end end
        local l = newListing(G, m, rnd, kind, #list >= 3 and band or nil)
        m.list[#m.list + 1] = l
        b[l.band] = b[l.band] + 1
      end
    end
  end
end

-- Market time is active play time. Free slots are filled immediately after sales and expiries.
function M.marketTick(G, g, dtMin, rnd)
  rnd = rnd or math.random
  local m = g.market
  if type(m) ~= 'table' or (m.v ~= 3 and m.v ~= 4 and m.v ~= 5 and m.v ~= M.MARKET_V) then
    m = { v = M.MARKET_V, t = 0, seq = 0, list = {} }
    g.market = m
  end
  m.t = m.t + (dtMin or 0)
  local reprice = m.v ~= M.MARKET_V   -- listings from before the current work-vehicle prices
  local was = m.v == 5 and WORK_PRICE_V5 or {}
  for i = #m.list, 1, -1 do
    local l = m.list[i]
    l.kind = l.kind or kindOf(G, l.model, l.key)
    if reprice and tonumber(l.price) then l.price = round5(l.price * M.kindFactor(l.kind) / (was[l.kind] or 1)) end
    -- a listing saved before the minimum price (it could be 0) costs at least that now
    l.price = math.max(M.MIN_CAR_PRICE, tonumber(l.price) or 0)
    if not l.band then
      local list = kindPools(G)[l.kind] or {}
      for n, c in ipairs(list) do
        if c.model == l.model and c.key == l.key then l.band = bandOf(list, n) break end
      end
    end
    l.gone = math.min(l.gone, l.listedAt + M.MARKET_LIFE_MIN[2])
    if l.gone <= m.t and not (g.preview and g.preview.id == l.id) and not visiting(m, l) then table.remove(m.list, i) end
  end
  m.v = M.MARKET_V
  topUp(G, g, rnd)
  return m
end

-- The listings, cheapest first (filter: text in the name). Each also says how long it has been listed / has left.
function M.market(g, filter)
  local m = g.market
  local out = {}
  filter = filter and filter ~= '' and filter:lower() or nil
  for _, l in ipairs(m and m.list or {}) do
    if not filter or l.name:lower():find(filter, 1, true) then
      out[#out + 1] = { id = l.id, model = l.model, key = l.key, name = l.name, km = l.km, condition = l.condition,
        missing = l.wearVersion == WEAR_VERSION and l.missing and #l.missing or nil, kind = l.kind,
        faults = M.listingFaults(l),
        price = l.price, isNew = (m.t - l.listedAt) < 15, held = g.preview and g.preview.id == l.id or nil,
        reserved = visiting(m, l) or nil, at = l.at,
        leftS = math.max(0, math.ceil((l.gone - m.t) * 60)), leftMin = math.max(0, math.floor(l.gone - m.t + 0.5)) }
    end
  end
  table.sort(out, function(a, b) if a.price ~= b.price then return a.price < b.price end return a.id < b.id end)
  return out
end

-- A listing's worn components for the phone ({ id, name, text, cost }), nil when it has none.
function M.listingFaults(l)
  local list = faults.describe(l)
  return #list > 0 and list or nil
end

-- What the game applies to a listing while you look at it (the same as once it is yours).
function M.listingNative(l)
  local car = {}
  faults.onBuy(car, l.faults)
  return faults.native(car)
end

local function findListing(g, id)
  for i, l in ipairs(g.market and g.market.list or {}) do if l.id == id then return l, i end end
end
M.findListing = findListing

-- Buys listing `id`; your car is traded in. While looking at that car, you keep the one you're in (no respawn).
-- Returns ok, message, listing. A car bought without a look gets its missing parts once it has spawned (core).
function M.buyListing(G, g, career, id, keepCar)
  if g.pendingUsed then return false, 'Wait for your car to finish loading its parts' end
  local l, i = findListing(g, id)
  if not l then return false, 'That car has been sold to someone else' end
  local here = g.preview and g.preview.id == id
  if g.preview and not here then return false, 'Go back to your car first' end
  if here and not g.preview.ready then return false, g.preview.error or 'Wait for the preview to load' end
  if here then
    local v = G.vehicle()
    if not v or v.model ~= l.model or (G.isOwned and not G.isOwned(v)) then
      return false, 'Sit in the car you are looking at first'
    end
  end
  if here then keepCar = g.preview.keepCar end
  local ok, msg = M.buyCar(G, g, career, l, { tradeIn = here and g.preview.tradeIn or nil, noSpawn = here,
    keepCar = keepCar })
  if ok then
    table.remove(g.market.list, i)
    if g.market.v == M.MARKET_V then M.marketTick(G, g, 0) end
    g.preview = nil
    faults.onBuy(g.car, l.faults)
    if here then
      g.car.wearVersion = l.wearVersion
    else
      g.pendingUsed = { missing = l.missing, finish = l.finish, wearVersion = l.wearVersion }
    end
  end
  return ok, msg, l
end

------------------------------------------------------------------------------------------ used cars are used
-- Exact stock parts for the Pigeon starter, including older saves. Keep the windshield, lights and driver's door.
local PIGEON_WEAR = { pigeon_door_R = true, pigeon_doorglass_L = true, pigeon_tailgate = true,
  pigeon_hood = true, pigeon_grille = true, pigeon_bumper_F = true }
local PANELS = { 'bumper', 'door', 'hood', 'bonnet', 'tailgate', 'trunk', 'hatch', 'grille', 'glass', 'window', 'fender' }
local PANEL_HARDWARE = { 'panel_', 'detent', 'handle', 'hinge' }
local TRIM = { 'mirror', 'spoiler', 'wing', 'mudflap', 'skirt', 'sunroof', 'bullbar', 'flare',
  'splitter', 'diffuser', 'molding', 'moulding', 'badge', 'lettering', 'runningboard' }
local ESSENTIAL = { 'engine', 'transmission', 'gearbox', 'diff', 'driveshaft', 'axle', 'suspension', 'spring', 'damper',
  'shock', 'strut', 'coilover', 'wheel', 'tire', 'tyre', 'brake', 'steer', 'fuel', 'tank', 'radiator', 'cooling',
  'intake', 'exhaust', 'frame', 'chassis', 'battery', 'pedal', 'shifter', 'seat', 'windshield', 'windscreen',
  'headlight', 'taillight', 'head_light', 'tail_light', 'stoplight', 'bulb', 'lamp', 'signal', 'indicator',
  'foglight', 'sidemarker', 'reverse_light', 'cargo', 'licenseplate', 'swingarm' }

local function containsAny(s, words)
  for _, word in ipairs(words) do if s:find(word, 1, true) then return true end end
  return false
end

local function canRemove(G, v, path, starter)
  local def = vehicleSlot(G, v, path)
  if not def or def.coreSlot then return false end
  local pigeonStarter = starter and v.model == M.STARTER_MODEL
  for childPath, part in pairs(v.slotPartMap) do
    if part ~= '' and part ~= 'none' and childPath:sub(1, #path) == path then
      local child = slotId(childPath)
      if pigeonStarter and childPath ~= path and child ~= part then return false end
      local frontPlate = pigeonStarter and slotId(path) == 'pigeon_bumper_F' and part == 'pigeon_licenseplate_F'
      if not frontPlate and containsAny((child .. ' ' .. part):lower(), ESSENTIAL) then return false end
    end
  end
  return true
end

local function planMissing(G, v, condition, starter, rnd)
  local pigeon = starter and v.model == M.STARTER_MODEL
  local count = math.min(10, math.ceil(math.max(0, 0.85 - (condition or 1)) * 14))
  if count == 0 then return {} end
  local panels, trim = {}, {}
  for path, part in pairs(v.slotPartMap) do
    local id = slotId(path)
    if id and part ~= '' and part ~= 'none' then
      local key = id:lower()
      local visible = containsAny(key, PANELS) and not containsAny(key, PANEL_HARDWARE)
      local eligible = pigeon and id == part and PIGEON_WEAR[id] or not pigeon and (visible or containsAny(key, TRIM))
      if eligible and canRemove(G, v, path, starter) then
        local group = (pigeon or visible) and panels or trim
        group[#group + 1] = { path = path, name = info(G, v.ioCtx, part).name }
      end
    end
  end
  table.sort(panels, function(a, b) return a.path < b.path end)
  if pigeon then return panels end
  table.sort(trim, function(a, b) return a.path < b.path end)
  local missing = {}
  for _, candidates in ipairs({ panels, trim }) do
    while #missing < count and #candidates > 0 do
      local part = table.remove(candidates, math.floor(rnd() * #candidates) + 1)
      local overlaps = false
      for _, other in ipairs(missing) do
        if part.path:sub(1, #other.path) == other.path or other.path:sub(1, #part.path) == part.path then
          overlaps = true
          break
        end
      end
      if not overlaps then missing[#missing + 1] = part end
    end
  end
  table.sort(missing, function(a, b) return a.name < b.name end)
  return missing
end

local PAINT_PATH = '/paint_design/'
local PAINT_FIELDS = { 'roughness', 'metallic', 'clearcoat', 'clearcoatRoughness' }

local function paintSkin(tree)
  local slot = tree and tree.children and tree.children.paint_design
  return slot and slot.chosenPartName
end

local function weatheredSkin(G, v)
  if paintSkin(v.tree) ~= '' then return end
  local def = vehicleSlot(G, v, PAINT_PATH)
  if not def then return end
  local variants = G.compatible and G.compatible(v.ioCtx, def) or {}
  local names = { v.model .. '_skin_rust', v.model .. '_skin_old' }
  if v.model == 'miramar' then
    for _, part in pairs(v.slotPartMap) do
      if part:find('miramar_body_ute', 1, true) then table.insert(names, 1, 'miramar_skin_rust_ute') break end
    end
  end
  local preferred = {}
  for _, name in ipairs(names) do preferred[name] = true end
  for _, name in ipairs(variants) do
    if not preferred[name] then
      local item = info(G, v.ioCtx, name)
      local title = item and item.name:lower() or ''
      if title:match('^old paint') or title:match('^rusted .*paint') or title:match('^weathered paint') then
        names[#names + 1] = name
      end
    end
  end
  for _, name in ipairs(names) do
    local item = info(G, v.ioCtx, name)
    if item.jbeam then return item.part, item.name end
  end
end

local function planFinish(G, v, condition)
  local finish = {}
  if condition >= 0.78 then return finish end
  local original = v.config and v.config.paints
  if type(original) == 'table' and #original > 0 then
    local wear = math.min(1, (0.78 - condition) / 0.56)
    local paints = {}
    for _, paint in ipairs(original) do
      local color = type(paint) == 'table' and paint.baseColor
      if type(color) ~= 'table' or not tonumber(color[1]) or not tonumber(color[2]) or not tonumber(color[3]) then
        paints = {}
        break
      end
      local neutral = 0.22 + (0.21 * color[1] + 0.72 * color[2] + 0.07 * color[3]) * 0.25
      local fade = 0.55 * wear
      paints[#paints + 1] = {
        baseColor = { color[1] * (1 - fade) + neutral * fade, color[2] * (1 - fade) + neutral * fade,
          color[3] * (1 - fade) + neutral * fade, color[4] },
        roughness = math.max(paint.roughness or 0, 0.45 + 0.5 * wear),
        metallic = (paint.metallic or 0) * (1 - 0.95 * wear),
        clearcoat = (paint.clearcoat or 0) * math.max(0, 1 - 1.8 * wear),
        clearcoatRoughness = math.max(paint.clearcoatRoughness or 0, 0.4 + 0.55 * wear),
      }
    end
    if #paints > 0 then finish.paints, finish.name = paints, 'Faded matte paint' end
  end
  if condition <= 0.62 then
    local skin, name = weatheredSkin(G, v)
    if skin then finish.skin, finish.name = skin, name end
  end
  return finish
end

local function closePaint(a, b)
  return type(a) == 'number' and type(b) == 'number' and math.abs(a - b) < 0.002
end

local function finishApplied(v, finish)
  if finish.skin and paintSkin(v.tree) ~= finish.skin then return false end
  local paints = v.config and v.config.paints or {}
  for i, expected in ipairs(finish.paints or {}) do
    local actual = paints[i]
    if not actual or not actual.baseColor then return false end
    for channel = 1, 3 do
      if not closePaint(actual.baseColor[channel], expected.baseColor[channel]) then return false end
    end
    for _, field in ipairs(PAINT_FIELDS) do
      if not closePaint(actual[field], expected[field]) then return false end
    end
  end
  return true
end

-- Prepare and verify against the live slot map. A respawn request alone does not confirm any removal.
function M.prepareUsed(G, g, car, setup, rnd)
  local v = G.vehicle()
  if not v or v.model ~= car.model or (G.isOwned and not G.isOwned(v)) or not v.tree or not v.ioCtx
    or type(v.slotPartMap) ~= 'table' or not next(v.slotPartMap) then
    return false
  end
  if setup.wearVersion ~= WEAR_VERSION or not setup.missing then
    setup.missing = planMissing(G, v, car.condition, setup.starter, rnd or math.random)
    setup.finish = planFinish(G, v, car.condition or 1)
    setup.wearVersion = WEAR_VERSION
  end
  if setup.starter and setup.box == nil then setup.box = M.planBox(G, v) or false end
  local box = setup.box
  if box and v.slotPartMap[box.path] == box.part then car.box = box.name box = nil end
  local remaining = {}
  for _, part in ipairs(setup.missing) do
    local installed = v.slotPartMap[part.path]
    if installed and installed ~= '' and installed ~= 'none' then remaining[#remaining + 1] = part end
  end
  local finish = setup.finish or {}
  -- a box the game would not fit twice is given up: the wear and paint still have to apply
  if box and (setup.attempts or 0) >= 2 then setup.box, box = false, nil end
  if #remaining == 0 and not box and finishApplied(v, finish) then return true end
  setup.attempts = (setup.attempts or 0) + 1
  if setup.attempts > 3 then return false, 'BeamNG could not apply the wear to this car.' end
  local config = G.captureConfig(v)
  if not config then return false end
  for _, part in ipairs(remaining) do
    if not canRemove(G, v, part.path, setup.starter) or not M.setInTree(config.partsTree, part.path, '') then
      return false, 'This car’s parts configuration has changed.'
    end
  end
  if finish.skin and not M.setInTree(config.partsTree, PAINT_PATH, finish.skin) then
    return false, 'This car’s paint slot is unavailable.'
  end
  if finish.paints then config.paints = finish.paints end
  -- (a box slot that has gone with a removed part is no reason to fail: the starter bag stands in)
  if box and not M.setInTree(config.partsTree, box.path, box.part) then setup.box = false end
  M.expectFix(g)
  local ok, err = pcall(G.applyConfig, v, config)
  if not ok and log then log('W', 'cargoEarth', 'Could not apply used car parts: ' .. tostring(err)) end
  return false
end

------------------------------------------------------------------------------------------ a look at a used car
-- You sit in the car for sale (your own is put away with its parts); buy it as it is, or go back to your car.
function M.previewStart(G, g, id, keepCar)
  local l = findListing(g, id)
  if not l then return false, 'That car has been sold to someone else' end
  if g.preview then return false, 'Go back to your car first' end
  if g.pendingUsed then return false, 'Wait for your car to finish loading its parts' end
  if g.car and not M.inOwnCar(G, g) then return false, 'Sit in your car first (Bring my car)' end
  if (g.repair or 0) > 0 then return false, 'Repair your car first' end
  if g.car and g.car.loaner then keepCar = true end
  if not captureCurrent(G, g) then return false, 'Could not save the current car configuration.' end
  if (g.repair or 0) > 0 then return false, 'Repair your car first' end
  local tradeIn = not keepCar and M.tradeInQuote(G, g) or 0
  M.expectFix(g)
  local ok, err = pcall(G.spawn, l.model, l.key)
  if not ok then return false, 'Car not spawned: ' .. tostring(err) end
  g.preview = { id = id, tradeIn = tradeIn, keepCar = keepCar and g.car ~= nil, ready = false,
    missing = l.missing, finish = l.finish, wearVersion = l.wearVersion }
  return true, 'Have a look at the ' .. l.name .. '. Drive it around, then buy it or go back to your car.'
end

-- Once the car for sale has spawned: its missing parts come off (the same ones each time you look). rnd for tests.
function M.previewReady(G, g, rnd)
  local p = g.preview
  if not p or p.ready or p.error then return false end
  local l = findListing(g, p.id)
  if not l then return false end
  local ready, why = M.prepareUsed(G, g, l, p, rnd)
  p.ready, p.error = ready, why
  if ready then
    l.missing, l.finish, l.wearVersion = p.missing, p.finish, p.wearVersion
    if G.applyCondition then pcall(G.applyCondition, l.km, l.condition, M.listingNative(l)) end
  end
  return ready
end

-- The configuration that recreates the career car, including older saves.
function M.savedConfig(car)
  if type(car.config) == 'table' then return car.config end
  -- Older saves recorded the chosen part at each slot path, a format BeamNG can also spawn.
  if type(car.parts) == 'table' and next(car.parts) then
    return { format = 2, model = car.model, parts = car.parts }
  end
end

-- Back to your own car after looking at a dealer listing.
function M.previewEnd(G, g)
  if not g.preview then return false, 'Not looking at a car' end
  if not g.car then g.preview = nil return true, 'Back without a car' end
  M.expectFix(g)
  local ok, err = pcall(G.spawn, g.car.model, g.car.key, M.savedConfig(g.car))
  if not ok then return false, 'Car not spawned: ' .. tostring(err) end
  g.damageBaseline, g.restoringDamage = nil, nil
  g.preview, g.carriedRepair, g.lastDamage = nil, g.repair or 0, 0
  return true, 'Back in your ' .. g.car.name .. '.'
end

-- The starter: the cheapest config of STARTER_MODEL (or the cheapest car at all).
function M.starter(G, model)
  model = model or M.STARTER_MODEL
  local list = G.configs() or {}
  local best, anyOfModel
  for _, c in ipairs(list) do
    local value = tonumber(c.value)
    if c.model == model then
      anyOfModel = anyOfModel or c
      if value and value > 0 and (not best or value < tonumber(best.value)) then best = c end
    end
  end
  best = best or anyOfModel   -- no prices in this game version: any config of the model
  if not best then
    for _, c in ipairs(list) do
      local value = M.configValue(c)
      if value and M.isCar(c) and (not best or value < tonumber(best.value)) then best = c end
    end
  end
  return best
end

-- A new career: little money, the starter car. Returns ok, message.
function M.start(G, g, career, model)
  local s = M.starter(G, model)
  if not s then return false, 'No car configs found' .. (G.lastError and (': ' .. G.lastError) or '') end
  M.expectFix(g)
  local ok, err = pcall(G.spawn, s.model, s.key)
  if not ok then return false, 'Starter car not spawned: ' .. tostring(err) end
  career.money = M.START_MONEY
  g.started = true
  g.car = { model = s.model, key = s.key, name = (s.brand and (s.brand .. ' ') or '') .. (s.name or s.key),
    km = STARTER_KM, condition = STARTER_CONDITION, starter = true }
  g.pendingUsed = { starter = true }
  g.repair, g.debt, g.lastDamage, g.inventory, g.spent, g.carriedRepair = 0, 0, 0, {}, 0, nil
  g.debtParts, g.debtLog, g.salvage = nil, nil, nil
  g.priceV = M.PRICE_V
  return true, 'Your car: ' .. g.car.name .. '. ' .. M.START_MONEY .. ' CZK to start.'
end

-- Older starters had no condition, or had the original three stripped slots. Preserve fitted replacements.
function M.updateStarter(g)
  local c = g.car
  if not c or g.pendingUsed or c.loaner or c.wearVersion == WEAR_VERSION then return end
  if not c.starter then
    if c.model ~= M.STARTER_MODEL or c.key ~= 'base' then return end
    if c.condition ~= nil then
      if c.condition ~= STARTER_CONDITION or not c.parts then return end
      local parts = {}
      for path, part in pairs(c.parts) do parts[slotId(path) or path] = part end
      if parts.pigeon_frame ~= 'pigeon_frame' then return end
      if parts.pigeon_door_R and parts.pigeon_door_R ~= '' or parts.pigeon_doorglass_L and parts.pigeon_doorglass_L ~= ''
        or parts.pigeon_tailgate and parts.pigeon_tailgate ~= '' then return end
    end
  end
  c.starter, c.condition = true, c.condition or STARTER_CONDITION
  g.pendingUsed = { starter = true }
end

-- Check the tracked vehicle as well as its model, so another car of the same model stays separate.
local function owns(G, g, v)
  return g.car and not g.preview and v and v.model == g.car.model and (not G.isOwned or G.isOwned(v))
end

function M.inOwnCar(G, g)
  if not g.started then return true end
  return owns(G, g, G.vehicle()) and true or false
end

-- Keep the full spawn configuration and the slot map used by older saves.
function M.remember(G, g, vehicle)
  local v = vehicle or (G.ownedVehicle and G.ownedVehicle()) or G.vehicle()
  if not owns(G, g, v) or type(v.slotPartMap) ~= 'table' then return false end
  local parts = {}
  for k, p in pairs(v.slotPartMap) do parts[k] = p end
  g.car.parts = parts
  M.noteValue(G, g, v)
  if G.captureConfig then g.car.config = G.captureConfig(v) or g.car.config end
  return true
end

-- Puts remembered parts back on a freshly spawned car of the right model. Returns true when it did something.
function M.restore(G, g)
  local v = G.vehicle()
  if not g.car or not g.car.parts or not v or v.model ~= g.car.model or not v.tree then return false end
  local changed = false
  for path, part in pairs(g.car.parts) do
    if v.slotPartMap[path] ~= part and M.setInTree(v.tree, path, part) then changed = true end
  end
  if changed then M.expectFix(g) pcall(G.applyTree, v.tree) end
  return changed
end

return M

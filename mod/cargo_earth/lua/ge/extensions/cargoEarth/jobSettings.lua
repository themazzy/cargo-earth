-- Independent distance profiles. Defaults describe normal jobs; editable limits are separate.
local M = {}
M.MAX_KM = 800
M.COURIER_MAX_KM = 20
M.NEAR_MAX = {courier = 25, taxi = 15, tow_light = 25, tow_heavy = 25, parcels = 30, parts = 50}
M.types = {
  {id = 'courier', name = 'Food and groceries', mode = 'courier'},
  {id = 'taxi', name = 'Taxi rides', mode = 'taxi'},
  {id = 'parts', name = 'Parts runs (SUV/pickup)', mode = 'trucking', legacyTier = 'suv'},
  {id = 'parcels', name = 'Parcel rounds (van)', mode = 'trucking', legacyTier = 'van'},
  {id = 'tow_light', name = 'Tow jobs (car trailer)', mode = 'trucking'},
  {id = 'tow_heavy', name = 'Tow jobs (flatbed trailer)', mode = 'trucking'},
  {id = 'fuel', name = 'Fuel station resupply', mode = 'trucking'},
  {id = 'freight_van', name = 'Freight: own van', mode = 'trucking', tier = 'van', legacyTier = 'van'},
  {id = 'freight_rigid', name = 'Freight: own box truck', mode = 'trucking', tier = 'rigid', legacyTier = 'rigid'},
  {id = 'freight_semi', name = 'Freight: own semi', mode = 'trucking', tier = 'semi', legacyTier = 'semi'},
  {id = 'company_van', name = 'Company contracts: van', mode = 'trucking', tier = 'van', company = true},
  {id = 'company_rigid', name = 'Company contracts: box truck', mode = 'trucking', tier = 'rigid', company = true},
  {id = 'company_semi', name = 'Company contracts: semi', mode = 'trucking', tier = 'semi', company = true},
  {id = 'bus', name = 'Mapped bus lines', mode = 'bus'},
  {id = 'coach', name = 'Intercity coaches', mode = 'bus'},
}

-- what the distance fields are called for a job type
function M.labels(id)
  if id == 'coach' then return { nearKm = 'Coach station within', minKm = 'Shortest ride', maxKm = 'Longest ride' } end
  local word = id == 'taxi' and 'ride' or id == 'courier' and 'delivery' or id == 'parcels' and 'round'
    or (id or ''):find('tow_', 1, true) == 1 and 'tow' or 'job'
  return { nearKm = 'Pickups within', minKm = 'Shortest ' .. word, maxKm = 'Longest ' .. word }
end

function M.type(id)
  for _, t in ipairs(M.types) do if t.id == id then return t end end
end

function M.defaults(id)
  local t = M.type(id)
  if not t then return nil end
  if id == 'courier' then return require('cargoEarth/food').defaults end
  if id == 'taxi' then return require('cargoEarth/taxi').defaults end
  if id == 'bus' then return {} end -- mapped lines keep their actual routes
  if id == 'coach' then return require('cargoEarth/coach').defaults end
  if t.company then
    local range = require('cargoEarth/employment').KM[t.tier]
    return {nearKm = 25, minKm = range[1], maxKm = range[2]}
  end
  if t.tier then
    local tier = require('cargoEarth/haul').tiers[t.tier]
    return {nearKm = 30, minKm = tier.minKm, maxKm = tier.maxKm}
  end
  if id == 'parts' then return {nearKm = 15, minKm = 5.2, maxKm = 39} end
  if id == 'parcels' then return {nearKm = 20, minKm = 0.5, maxKm = 100} end
  if id == 'fuel' then return {nearKm = 40, minKm = 15, maxKm = 150} end
  return {nearKm = 8, minKm = 3.9, maxKm = 39} -- loaded tow leg, before borrowed-trailer legs
end

function M.bounds(id)
  if id == 'bus' then return {} end
  -- Defaults stay as they are; these are only how far a player may set them (Jan, 2026-12-04). Food orders need
  -- customer addresses, which reach about 20 km around a restaurant at most; taxi rides past 25 km go to far towns
  -- (cargoEarth/taxifar), so a taxi may go as far as freight.
  local max = id == 'courier' and M.COURIER_MAX_KM or id == 'parcels' and 100 or M.MAX_KM
  -- Pickup radius: address-based jobs (taxi, tow, parcels) copy every address in that radius on each refresh, so
  -- they stay local; depot-based work (freight, contracts, fuel) may look further.
  if id == 'coach' then return {nearKm = {1, 30}, minKm = {10, M.MAX_KM}, maxKm = {10, M.MAX_KM}} end
  local near = M.NEAR_MAX[id] or 200
  return {nearKm = {0.5, near}, minKm = {0.5, max}, maxKm = {0.5, max}}
end

local function finite(value)
  return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

function M.resolve(byMode, id)
  local t, defaults = M.type(id), M.defaults(id)
  if not t then return nil end
  local source = byMode[t.mode] or {}
  local saved = source.jobRanges and source.jobRanges[id]
  local legacy = {}
  if saved == nil then
    if id == 'courier' or id == 'taxi' then legacy = source
    elseif t.legacyTier then
      local range = source.freightRanges and source.freightRanges[t.legacyTier] or {}
      legacy = {nearKm = range.nearKm or source.nearKm,
        minKm = range.minKm or (t.legacyTier == 'semi' and source.minKm),
        maxKm = range.maxKm or (t.legacyTier == 'semi' and source.maxKm)}
      -- Older shared settings were restricted by these generators before use.
      if id == 'parts' then
        legacy.nearKm = math.min(tonumber(legacy.nearKm) or defaults.nearKm, defaults.nearKm)
        legacy.minKm = math.max(tonumber(legacy.minKm) or defaults.minKm, defaults.minKm)
        legacy.maxKm = math.min(tonumber(legacy.maxKm) or defaults.maxKm, defaults.maxKm)
      elseif id == 'parcels' then
        legacy.nearKm = math.min(tonumber(legacy.nearKm) or defaults.nearKm, defaults.nearKm)
      end
    elseif id == 'fuel' then legacy = {nearKm = source.nearKm} end
  end
  local out, bounds = {}, M.bounds(id)
  for _, key in ipairs({'nearKm', 'minKm', 'maxKm'}) do
    if bounds[key] then
      local value = saved and saved[key] or legacy[key]
      if not finite(value) then value = defaults[key] end
      out[key] = math.max(bounds[key][1], math.min(bounds[key][2], value))
    end
  end
  if out.minKm and out.minKm > out.maxKm then out.minKm = out.maxKm end
  return out
end

function M.set(byMode, id, values)
  local t, bounds = M.type(id), M.bounds(id)
  if not t or id == 'bus' or type(values) ~= 'table' then return false, 'Pick a job type.' end
  local out = {}
  for _, key in ipairs({'nearKm', 'minKm', 'maxKm'}) do
    local n = tonumber(values[key])
    if not finite(n) or n < bounds[key][1] or n > bounds[key][2] then
      return false, string.format('%s must be between %g and %g km.', key, bounds[key][1], bounds[key][2])
    end
    out[key] = n
  end
  if out.minKm > out.maxKm then return false, 'Min must not exceed max.' end
  byMode[t.mode] = byMode[t.mode] or {}
  local source = byMode[t.mode]
  source.jobRanges = source.jobRanges or {}
  source.jobRanges[id] = out
  return true
end

function M.reset(byMode, id)
  local t = M.type(id)
  if not t or id == 'bus' then return false end
  byMode[t.mode] = byMode[t.mode] or {}
  local source = byMode[t.mode]
  source.jobRanges = source.jobRanges or {}
  source.jobRanges[id] = {} -- explicit defaults override any older shared settings
  return true
end

return M

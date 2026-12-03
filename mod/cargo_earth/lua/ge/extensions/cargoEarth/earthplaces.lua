-- cargoEarth/earthplaces: when the Cargo Earth helper is off or failing, the places around the player come from
-- BeamNG.Earth itself (modding API 1.4 places(): Overture places from the map cells the app has, 3 km round a point).
-- Fewer than the helper streams (no addresses: customers and passengers are other named places), but the game stays
-- playable (Jan's review, 2026-11-30). The answer is turned into the helper's /v1/area shape, so the rest of the mod
-- takes it as it takes a helper area, and helper areas add their own rows when it is back.
-- Pure rules plus a tick that is handed the Earth call.
local M = {}
M.TILE = 0.05           -- the helper's address tile size
M.RADIUS_M = 3000
M.LIMIT = 200           -- rows a page
M.PAGES = 4             -- pages asked for one area at most
M.RETRY_S = 60          -- a failed or empty area is asked again after this long
M.RELEASE = 'earth-places'

-- Overture categories, as the helper reads them (cargo_earth_helper.py FOOD, CATS, FUEL, AUTO_RULES, DEPOT_RULES), in
-- Lua patterns over the category text.
M.FOOD = { restaurant = true, fast_food_restaurant = true, casual_eatery = true, cafe = true, coffee_shop = true,
  food_truck_stand = true, food_court = true }
M.GROCERY = { grocery_store = true, supermarket = true, convenience_store = true }
-- (matched on the category and the NAME here, as Earth gives only the basic category: no short words like 'pho')
M.CATS = {
  { 'pizza', { 'pizza' } }, { 'burger', { 'burger' } },
  { 'asian', { 'asian', 'chinese', 'vietnam', 'thai', 'japan', 'sushi', 'korean', 'indian', 'ramen', 'noodle' } },
  { 'kebab', { 'kebab', 'turkish', 'middle_eastern', 'falafel', 'gyro', 'mediterranean', 'greek', 'lebanese' } },
  { 'italian', { 'italian', 'pasta' } }, { 'mexican', { 'mexican', 'latin', 'taco', 'burrito' } },
  { 'cafe', { 'cafe', 'coffee', 'bakery', 'pastry', 'dessert', 'cake', 'bagel', 'breakfast' } },
  { 'fastfood', { 'fast_food', 'chicken', 'hot_dog', 'sandwich', 'fried', 'fish_and_chips' } },
  { 'czech', { 'czech', 'european', 'traditional', 'pub', 'beer_garden', 'brasserie', 'gastropub', 'german', 'austrian' } },
}
M.FUEL = { gas_station = 'f', truck_gas_station = 'f', ev_charging_station = 'e' }
M.AUTOS = {
  { 'p', { 'auto_parts', 'automotive_parts', 'car_parts', 'tire_dealer', 'tire_shop', 'tire_store' } },
  { 'g', { 'auto_repair', 'automotive_repair', 'automotive_service', 'auto_service', 'car_repair', 'car_service',
    'auto_body', 'body_shop', 'collision', 'mechanic', 'oil_change', 'transmission_repair', 'car_dealer', 'truck_dealer',
    'commercial_vehicle_dealer', 'trailer_dealer', 'tire_repair' } },
  { 't', { 'airport', 'train_station', 'railway_station', 'bus_station', 'museum', 'tourist_attraction', 'landmark',
    'castle', 'palace', 'monument', 'zoo', 'aquarium', 'amusement_park', 'theme_park', 'stadium', 'concert_hall',
    'opera', 'theatre', 'theater', 'cathedral', 'basilica', 'botanical_garden', 'observatory', 'hotel', 'resort',
    'convention_center', 'exhibition_center' } },
}
-- the helper's confidence floors: restaurants, workplaces and car places 0.7, filling stations 0.5 (no value: kept)
M.MIN_CONF, M.FUEL_MIN_CONF = 0.7, 0.5
-- a yard's or fuel depot's type in the freight catalogue (the helper's WORKPLACE_RULES; first match wins)
M.WORKPLACES = {
  { 'fuel_depot', { 'fuel_depot', 'fuel_terminal', 'oil_refiner', 'petroleum', 'oil_and_gas', 'fuel_supplier' } },
  { 'automotive', { 'automotive_parts_manufactur', 'car_manufactur', 'vehicle_manufactur', 'automobile_manufactur',
    'auto_manufactur' } },
  { 'steelworks', { 'steel', 'foundry', 'metal_supplier', 'smelt' } },
  { 'chemical', { 'chemical', 'pharmaceutical_manufactur', 'plastic_manufactur', 'plastic_fabricat', 'plastics' } },
  { 'sawmill', { 'sawmill', 'lumber', 'timber', 'wood_product' } },
  { 'brewery', { 'brewery', 'distillery', 'winery' } },
  { 'food', { 'food_processing', 'food_manufactur', 'food_production', 'dairy_manufactur', 'meat_process',
    'meat_packing', 'slaughter', 'beverage_manufactur', 'bottling' } },
  { 'glassworks', { 'glass_manufactur', 'glassblow', 'ceramic_manufactur', 'porcelain' } },
  { 'concrete', { 'concrete', 'cement', 'brick' } },
  { 'scrap_yard', { 'scrap', 'recycl', 'waste_management' } },
  { 'quarry', { 'quarr', 'gravel' } },
  { 'port', { 'harbo', 'seaport', 'cargo_port' } },
  { 'rail_terminal', { 'rail_freight', 'intermodal', 'container_terminal', 'freight_terminal' } },
  { 'power_plant', { 'power_plant', 'power_station', 'energy_plant' } },
  { 'logistics', { 'warehous', 'logistic', 'freight', 'courier', 'distribution', 'wholesal', 'storage_facilit',
    'shipping_cent', 'trucking' } },
  { 'metalworks', { 'metal_fabricat', 'machine_shop', 'machinery', 'industrial_equipment', 'tool_manufactur', 'metal' } },
  { 'factory', { 'manufactur', 'factory', 'industrial_company', 'textile_mill', 'electronics_manufactur', 'paper_mill' } },
}
M.DEPOTS = {
  { 'fuel', { 'fuel_depot', 'fuel_terminal', 'oil_refiner', 'petroleum', 'fuel_supplier' } },
  { 'yard', { 'warehous', 'distribution', 'logistics', 'wholesale', 'courier', 'freight', 'shipping', 'manufactur',
    'industrial', 'factory', 'sawmill', 'lumber' } },
  { 'shop', { 'hardware', 'home_improvement', 'building_material', 'furniture', 'electronics', 'appliance',
    'auto_parts', 'grocery', 'supermarket', 'hypermarket', 'department_store' } },
}

local function finite(x) return type(x) == 'number' and x == x and x ~= math.huge and x ~= -math.huge end

local function first(rules, text)
  for _, r in ipairs(rules) do
    for _, word in ipairs(r[2]) do
      if text:find(word, 1, true) then return r[1] end
    end
  end
end

-- One query covers RADIUS_M round the player, so its key is a cell of CELL degrees (about 2 km), not a whole helper
-- area: driving on asks again for the next cell (Codex). 'earth:' keys never replace a helper area's rows.
M.CELL = 0.02
function M.key(lat, lon) return 'earth:' .. math.floor(lat / M.CELL) .. '_' .. math.floor(lon / M.CELL) end
local function tileKey(lat, lon) return math.floor(lat / M.TILE) .. '_' .. math.floor(lon / M.TILE) end

-- Earth's places { id, name, category, lat, lon, open } -> a helper area for `key` (the same rows the helper sends).
function M.area(key, places, gen)
  local out = { key = key, release = M.RELEASE .. (gen and (':' .. gen) or ''), areaFormat = 'earth', restaurants = {}, grocers = {}, fuel = {},
    autos = {}, depots = {}, tiles = {}, houses = false }
  for _, p in ipairs(type(places) == 'table' and places or {}) do
    local lat, lon, name = type(p) == 'table' and p.lat, type(p) == 'table' and p.lon, type(p) == 'table' and p.name
    if finite(lat) and finite(lon) and math.abs(lat) <= 90 and math.abs(lon) <= 180 and type(name) == 'string'
      and name ~= '' and p.open ~= 'permanently_closed' and p.open ~= 'temporarily_closed' then
      local id = 'earth:' .. tostring(p.id or string.format('%.5f,%.5f', lat, lon))
      local cat = type(p.category) == 'string' and p.category or ''
      local conf = tonumber(p.confidence)
      local sure, fuelSure = not conf or conf >= M.MIN_CONF, not conf or conf >= M.FUEL_MIN_CONF
      local la, lo = math.floor(lat * 1e6 + 0.5) / 1e6, math.floor(lon * 1e6 + 0.5) / 1e6
      -- a place Overture is unsure of is no pickup (the helper leaves these out too)
      if sure and M.FOOD[cat] then
        out.restaurants[#out.restaurants + 1] = { id, la, lo, la, lo, name, first(M.CATS, cat .. ' ' .. name:lower()) or 'other', '' }
      elseif sure and M.GROCERY[cat] then
        out.grocers[#out.grocers + 1] = { id, la, lo, la, lo, name, 'grocery', '' }
      end
      if M.FUEL[cat] and fuelSure then out.fuel[#out.fuel + 1] = { id, la, lo, name, M.FUEL[cat], '' } end
      local auto = sure and first(M.AUTOS, cat)
      if auto then
        local row = { id, la, lo, name, auto, '' }
        -- a new-car dealership (the helper's DEALER_RULES; Earth gives no brand, the name often has it)
        local dealer = auto == 'g' and not cat:find('used_car', 1, true) and
          ((cat:find('truck_dealer', 1, true) or cat:find('commercial_vehicle_dealer', 1, true)) and 'truck'
          or (cat:find('trailer_dealer', 1, true) and 'trailer') or (cat:find('car_dealer', 1, true) and 'car'))
        if dealer then row[7], row[8] = dealer, '' end
        out.autos[#out.autos + 1] = row
      end
      local depot = sure and first(M.DEPOTS, cat)
      if depot then
        local k = depot ~= 'shop' and (first(M.WORKPLACES, cat) or (depot == 'fuel' and 'fuel_depot' or 'industrial')) or nil
        out.depots[#out.depots + 1] = { id = id, n = name, g = { la, lo }, t = depot, k = k, town = '',
          source = 'BeamNG.Earth', access = 'candidate' }
      end
      -- every named place that isn't a pickup is somewhere an order or a passenger can go (no street addresses here)
      if sure and not M.FOOD[cat] and not M.FUEL[cat] then
        local t = tileKey(la, lo)
        out.tiles[t] = out.tiles[t] or {}
        table.insert(out.tiles[t], { la, lo, la, lo, name, '' })
      end
    end
  end
  return out
end

-- state: {} kept by the caller. Asks Earth for the area round the player when the helper can't: helperDown = true.
-- places(lat, lon, opts, cb) is Earth's call (nil when this Earth has none); onArea(area) gets each built area.
-- Returns true while the fallback is in use.
-- has(key): is that cell's data still indexed (the food index drops the oldest areas)? A dropped cell is asked again.
function M.tick(state, now, lat, lon, helperDown, places, onArea, has)
  if not helperDown or type(places) ~= 'function' or not (finite(lat) and finite(lon)) then
    state.active = nil
    return false
  end
  state.active = true
  state.done = state.done or {}
  state.clock = now   -- the time an answer lands (answers come in later frames)
  local key = M.key(lat, lon)
  local d = state.done[key]
  if d and d.ok and (d.stale or (has and not has(key))) then state.done[key], d = nil, nil end
  if d and (d.ok or now < (d.at or 0) + M.RETRY_S) then return true end
  if state.asking and now < state.asking + 160 then return true end
  state.asking, state.provisional = now, nil
  -- an answer to an older ask (timed out, or the car moved on to another cell) still lands for its own cell, but must
  -- not end the ask that runs now (that let a second ask start beside it)
  local token = {}
  state.token = token
  local function current() return state.token == token end
  state.askKey = key
  -- a late answer for a cell a newer ask covers (running, or done after this one began) is dropped: it would replace
  -- the newer places with older ones
  local function stale()
    if current() then return false end
    if state.asking and state.askKey == key then return true end
    local d2 = state.done[key]
    return d2 ~= nil and (d2.at or 0) > now
  end
  local rows, pages = {}, 0
  local function ask(cursor)
    local ok, id = pcall(places, lat, lon, { radius = M.RADIUS_M, limit = M.LIMIT, cursor = cursor }, function(r)
      if type(r) ~= 'table' or stale() then return end
      if r.pending then
        -- the full answer comes again once Earth has every cell (up to 2 minutes, or never on a dropped connection):
        -- what it has now is used meanwhile, and replaced by the full answer (a new release)
        if not cursor and current() and type(r.places) == 'table' and #r.places > 0 and not state.provisional then
          state.provisional = key
          state.gen = (state.gen or 0) + 1
          onArea(M.area(key, r.places, state.gen))
        end
        return
      end
      for _, p in ipairs(type(r.places) == 'table' and r.places or {}) do rows[#rows + 1] = p end
      pages = pages + 1
      if r.next and pages < M.PAGES then ask(r.next) return end
      if current() then state.asking, state.provisional, state.token = nil, nil, nil end
      -- when it came, not when it was asked: an empty answer that took 2 minutes waits RETRY_S from now
      state.done[key] = { ok = #rows > 0, at = state.clock or now, n = #rows }
      -- each answer is a new release, so an area asked again replaces the old one and takes back shared places
      state.gen = (state.gen or 0) + 1
      if #rows > 0 then onArea(M.area(key, rows, state.gen)) end
    end)
    if not ok or not id then
      if current() then state.asking, state.token = nil, nil end
      state.done[key] = { ok = false, at = now }
    end
  end
  ask(nil)
  return true
end

-- A cell was dropped from the index. Places it shared with its neighbours (the 3 km answers overlap) went with it, as
-- the first cell to bring a place owns it: neighbours within reach are asked again when the player is in one (Codex).
function M.dropped(state, key)
  local r, c = tostring(key):match('^earth:(%-?%d+)_(%-?%d+)$')
  if not r or type(state) ~= 'table' or type(state.done) ~= 'table' then return end
  r, c = tonumber(r), tonumber(c)
  local reach = math.ceil(M.RADIUS_M * 2 / 1000 / (M.CELL * 111)) + 1
  for dr = -reach, reach do
    for dc = -reach, reach do
      local d = state.done['earth:' .. (r + dr) .. '_' .. (c + dc)]
      if d and d.ok then d.stale = true end
    end
  end
  state.done[key] = nil
end

return M

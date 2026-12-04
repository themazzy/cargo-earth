-- Used cars at real sellers: a seller 1-15 km around you, buying on the spot, Route keeps it, delivery +15 %.
local usedsale = require('cargoEarth/usedsale')
local garage = require('cargoEarth/garage')

local configs = {}
for i = 1, 20 do
  configs[#configs + 1] = { model = 'covet', key = 'c' .. i, name = 'Covet ' .. i, value = 1000 * i, type = 'Car',
    bodyStyle = 'Hatchback' }
end
local G = { configs = function() return configs end, spawn = function() end, vehicle = function() return nil end }
local seed = 11
local rnd = function() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local g = garage.new()
g.started = true
garage.marketTick(G, g, 0, rnd)
assert(#g.market.list > 0)

-- addresses: { doorLat, doorLon, curbLat, curbLon, label, town }
local lat, lon = 50.08, 14.42
local addresses = {
  { 50.0801, 14.4201, 50.0801, 14.4201, 'Too close 1', 'Praha' },           -- ~0 km: not used
  { 50.13, 14.42, 50.13, 14.42, 'Seller St 1', 'Praha' },                   -- ~5.6 km
  { 50.16, 14.50, 50.16, 14.50, 'Seller St 2', 'Praha' },                   -- ~10.6 km
  { 50.60, 14.42, 50.60, 14.42, 'Too far 1', 'Liberec' },                   -- ~58 km: not used
}
local calls = 0
local fetch = function() calls = calls + 1 return addresses end
local n = usedsale.assign(g.market, lat, lon, fetch, function(k) return math.floor(rnd() * k) + 1 end)
assert(n == #g.market.list and calls == 1)
for _, l in ipairs(g.market.list) do
  local k = usedsale.away(l, lat, lon)
  assert(k >= usedsale.SPOT_KM[1] and k <= usedsale.SPOT_KM[2], 'seller 1-15 km away, got ' .. k)
  assert(l.at.n:find('Seller St'))
end
assert(usedsale.assign(g.market, lat, lon, fetch) == 0 and calls == 1, 'placed listings keep their seller')

-- buying: only at the seller (150 m); a listing without a seller anywhere
local l = g.market.list[1]
assert(not usedsale.canBuyHere(l, lat, lon))
assert(usedsale.canBuyHere(l, l.at.g[1] + 0.0005, l.at.g[2]), 'about 55 m from the seller')
assert(not usedsale.canBuyHere({ id = 0 }, lat, lon), 'no addresses known: delivery only')

-- Route keeps it past its expiry, and keeps its seller when you go far away
g.market.visit, g.market.visitUntil = l.id, g.market.t + usedsale.HOLD_MIN
l.gone = g.market.t
garage.marketTick(G, g, 5, rnd)
assert(garage.findListing(g, l.id) == l, 'kept while routed')
local before = l.at.n
usedsale.assign(g.market, 48.85, 2.35, { { 48.9, 2.35, 48.9, 2.35, 'Rue 1', 'Paris' } }, function() return 1 end)
assert(l.at.n == before, 'the routed seller stays')
for _, o in ipairs(g.market.list) do if o ~= l then assert(o.at.n == 'Rue 1', 'far listings get a new seller') end end
garage.marketTick(G, g, usedsale.HOLD_MIN + 1, rnd)
assert(not garage.findListing(g, l.id), 'kept only for a while')

-- delivery: +15 %, no fee, parked with its faults and parts to work out
l = g.market.list[1]
l.faults = nil
local career = { money = 1e6 }
local price = usedsale.deliveryPrice(l)
assert(price == math.floor(l.price * 1.15 / 5 + 0.5) * 5)
local ok, msg = usedsale.deliver(g, career, l, 'home', 5, 0.4)
assert(ok, msg)
assert(career.money == 1e6 - price and not garage.findListing(g, l.id))
local car = g.parked[#g.parked]
assert(car.model == l.model and car.km == l.km and car.condition == l.condition and car.pendingUsed and car.fuel.start == 0.4)
assert(not usedsale.deliver(g, career, g.market.list[1], 'home', 1, 0.4), 'no free spot')
-- driving it later works out its missing parts
g.car = { model = 'covet', key = 'c1', name = 'Old' }
assert(garage.switchCar(G, g, car.fleetId))
assert(g.car == car and g.pendingUsed and car.pendingUsed == nil)
print('Used cars: sellers 1-15 km around you, buying on the spot, Route keeps it, delivery checked')

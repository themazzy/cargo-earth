-- Long taxi rides: far towns' stations as destinations, open-road timing and the long-ride fare.
local taxi = require('cargoEarth/taxi')
local taxifar = require('cargoEarth/taxifar')
local profiles = require('cargoEarth/jobSettings')

-- settings: defaults unchanged, limits wider
local d = profiles.defaults('taxi')
assert(math.abs(d.maxKm - 15.6) < 1e-9 and math.abs(d.minKm - 1.95) < 1e-9 and d.nearKm == 1.5, 'taxi defaults stay')
assert(profiles.bounds('taxi').maxKm[2] == profiles.MAX_KM and profiles.bounds('taxi').minKm[2] == profiles.MAX_KM)
assert(profiles.bounds('courier').maxKm[2] == profiles.COURIER_MAX_KM and profiles.defaults('courier').maxKm <= 8)
local opts = {}
assert(profiles.set(opts, 'taxi', {nearKm = 5, minKm = 300, maxKm = 600}), 'a long ride can be set')
local r = profiles.resolve(opts, 'taxi')
assert(r.minKm == 300 and r.maxKm == 600)
assert(not taxifar.wanted(profiles.resolve({}, 'taxi')), 'default rides stay in the loaded areas')
assert(taxifar.wanted(r))

-- fares: every km pays the same (Jan: a long ride is its own reward)
assert(taxi.quote(10, 1, 'comfort').fare == 175, 'short fares unchanged')
assert(taxi.quote(415, 1, 'comfort').fare == 45 + 13 * 415, 'long rides keep the full rate per km')
assert(math.abs(taxi.driveMinutes(415) - (15 / 35 + 400 / 70) * 60) < 1e-9)

-- the helper side: towns in the ring, their stations
local cities = {
  {n = 'Near', cc = 'IN', lat = 19.1, lon = 72.9, pop = 900},
  {n = 'Pune', cc = 'IN', lat = 18.52, lon = 73.86, pop = 3000},
  {n = 'Nashik', cc = 'IN', lat = 20.0, lon = 73.79, pop = 1500},
  {n = 'Hyderabad', cc = 'IN', lat = 17.38, lon = 78.48, pop = 6800},
}
local st, asked, answers = {}, {}, {}
local function ask(path, done) asked[#asked + 1] = path answers[path] = done end
local p = {lat = 19.07, lon = 72.88}   -- Mumbai
local range = {nearKm = 5, minKm = 100, maxKm = 300}
taxifar.tick(st, 0, p, range, cities, ask)
assert(#st.towns == 2, 'only towns in the ring: ' .. #st.towns)
assert(#asked == 2 and asked[1]:find('/v1/stations', 1, true) == 1)
for _, t in ipairs(st.towns) do
  local path = string.format('/v1/stations?lat=%.4f&lon=%.4f', t.city.lat, t.city.lon)
  answers[path]({state = 'ready', stations = {{id = 'st-' .. t.city.n, n = t.city.n .. ' bus stand', k = 'bus', s = 2,
    g = {t.city.lat + 0.01, t.city.lon}, town = t.city.n}}})
end
assert(taxifar.status(st).ready == 2)
local far = taxifar.places(st, p.lat, p.lon, 0, 300)
assert(#far == 2 and far[1].far and far[1].id:find('farstation:', 1, true) == 1)
assert(#taxifar.places(st, p.lat, p.lon, 0, 50) == 0, 'the range limits the far places too')
-- a helper from before coach rides answers 404: stop asking
local old = {}
taxifar.tick(old, 0, p, range, cities, function(path, done) done(nil, 'HTTP 404') end)
assert(old.old)

-- offers: a far station becomes a long ride, never routed on the loaded roads, timed at open-road pace
local near = function() return {{19.07, 72.881, 19.07, 72.881, 'Pickup', 'Mumbai'}} end
local sights = function(lat, lon, a, b) return taxifar.places(st, lat, lon, a, b) end
local routed = 0
local offers = taxi.offers(near, sights, p.lat, p.lon, function(n) return n end,
  function(from, to) routed = routed + 1 return to[1] == 19.07 and 0.2 or nil end, {nearKm = 5, minKm = 100, maxKm = 300}, 4)
assert(#offers >= 1, 'a long ride is offered')
local ride = offers[1]
assert(ride.to.far and ride.km >= 100 and ride.km <= 300 and routed == #offers, 'only the pickup leg is routed')
assert(ride.minutes < ride.km / taxi.SPEED_KMH * 60, 'a long ride is timed at open-road pace')
-- a range starting far away leaves out the town's own places
local local_ = function() return {{id = 'museum', n = 'Museum', g = {19.08, 72.9}}} end
assert(#taxi.offers(near, local_, p.lat, p.lon, function(n) return n end, nil, {nearKm = 5, minKm = 100, maxKm = 300}, 4) == 0)
-- a village with no station mapped: the ride goes to the town's centre; an old helper too
local village = {}
taxifar.tick(village, 0, p, range, cities, function(path, done) done({state = 'ready', stations = {}}) end)
local centres = taxifar.places(village, p.lat, p.lon, 0, 300)
assert(#centres == 2 and centres[1].id:find('farstation:town:', 1, true) == 1 and centres[1].far, 'town centres')
assert(#taxifar.places(old, p.lat, p.lon, 0, 300) == 2, 'an old helper still gets town centres')
taxifar.tick(old, 10, {lat = 17.0, lon = 78.0}, {nearKm = 5, minKm = 20, maxKm = 100}, cities, function() error('no asks') end)
assert(old.towns[1] and old.towns[1].city.n == 'Hyderabad', 'an old helper still picks towns again after moving')
print('Taxi long rides: wider settings, far stations, open-road timing and long fares passed')

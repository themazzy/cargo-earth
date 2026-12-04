-- cargoEarth/usedsale: where a used car is sold and how you get it (Jan, 2026-12-03: like the new cars). Each listing
-- has a seller at a real address SPOT_KM around you. Either drive there and buy it on the spot (the car stands by the
-- road there, cargoEarth/usedshow), or have it delivered home or to the HQ for DELIVERY_MARKUP more, with no fee.
-- Pure logic: addresses are the courier's rows { doorLat, doorLon, curbLat, curbLon, label, town }.
local M = {}

local garage = require('cargoEarth/garage')
local faults = require('cargoEarth/faults')

M.SPOT_KM = { 1, 15 }        -- the seller is this far from you when the listing gets a place
M.FAR_KM = 30                -- a seller this far away (you moved or teleported) gets a new place nearer you
M.BUY_M = 150                -- buy it within this distance of the seller (Look at it works anywhere)
M.SHOW_M = 300               -- the routed seller's car (spawned hidden at Route) goes to the road this close
M.HIDE_M = 1500              -- and back up out of sight when you are this far again
M.RING_M = 40
M.HOLD_MIN = 60              -- a listing you set the route to is kept for you this many minutes of play
M.DELIVERY_MARKUP = 1.15     -- delivered home or to the HQ: this much dearer, no other fee
M.SAMPLES = 6                -- random points looked at for seller addresses (core.usedAddresses)

local km = require('cargoEarth/jobs').km
M.km = km

-- Is listing l kept for you (you set the route to it, not long ago)?
function M.held(m, l)
  return m and m.visit == l.id and (m.visitUntil or 0) > (m.t or 0) or false
end

-- Does any listing need a (new) seller place?
function M.needsPlace(m, lat, lon)
  for _, l in ipairs(m and m.list or {}) do
    local at = l.at
    if (not at or not at.g or km(lat, lon, at.g[1], at.g[2]) > M.FAR_KM) and not M.held(m, l) then return true end
  end
  return false
end

-- Gives each listing without a seller nearby one at a random address 1-15 km from lat, lon. addresses: the rows, or a
-- function that returns them (only called when a listing needs a place). rnd(n) -> 1..n. Returns how many got one.
function M.assign(m, lat, lon, addresses, rnd)
  if not (m and lat and lon) then return 0 end
  rnd = rnd or math.random
  local need = {}
  for _, l in ipairs(m.list or {}) do
    local at = l.at
    local far = not at or not at.g or km(lat, lon, at.g[1], at.g[2]) > M.FAR_KM
    if far and not M.held(m, l) then need[#need + 1] = l end
  end
  if #need == 0 then return 0 end
  if type(addresses) == 'function' then addresses = addresses() end
  if type(addresses) ~= 'table' or #addresses == 0 then return 0 end
  local near = {}
  for _, a in ipairs(addresses) do
    local k = a[3] and km(lat, lon, a[3], a[4])
    if k and k >= M.SPOT_KM[1] and k <= M.SPOT_KM[2] then near[#near + 1] = a end
  end
  if #near == 0 then near = addresses end
  for _, l in ipairs(need) do
    local a = near[rnd(#near)]
    l.at = { g = { a[3], a[4] }, d = { a[1], a[2] }, n = tostring(a[5] or 'Address'), town = tostring(a[6] or '') }
  end
  return #need
end

-- km from lat, lon to the listing's seller, or nil when it has none.
function M.away(l, lat, lon)
  if not (l.at and l.at.g and lat and lon) then return nil end
  return km(lat, lon, l.at.g[1], l.at.g[2])
end

-- May the listing be bought from here? A listing with no seller (no addresses known here) is delivered only
-- (Jan, 2026-12-03). True, or false and why.
function M.canBuyHere(l, lat, lon)
  if not l.at then return false, 'Delivery only.' end
  local k = M.away(l, lat, lon)
  if k and k * 1000 <= M.BUY_M then return true end
  return false, 'Drive to the seller first.'
end

function M.deliveryPrice(l)
  return math.floor((l.price or 0) * M.DELIVERY_MARKUP / 5 + 0.5) * 5
end

-- Delivered home or to the HQ: parked in My cars as it is (km, condition, faults; its missing parts are worked out
-- once you drive it). to: 'home' | 'hq'; limit: owned vehicles allowed; fuelStart: the tank the last owner left.
-- Returns ok, message, cost.
function M.deliver(g, career, l, to, limit, fuelStart)
  if (g.debt or 0) > 0 then return false, 'Pay your debt first.' end
  if g.preview then return false, 'Go back to your car first.' end
  if garage.ownedCount(g) >= limit then return false, to == 'hq' and 'Every bay is taken.' or 'Garage full.' end
  local cost = M.deliveryPrice(l)
  if (career.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed)', cost) end
  local _, i = garage.findListing(g, l.id)
  if not i then return false, 'That car has been sold to someone else' end
  career.money = career.money - cost
  table.remove(g.market.list, i)
  if g.market.visit == l.id then g.market.visit, g.market.visitUntil = nil, nil end
  local car = { model = l.model, key = l.key, name = l.name, km = l.km or 0, condition = l.condition or 1,
    paid = cost, firm = to == 'hq' or nil, fuel = { start = fuelStart or 0.3 },
    pendingUsed = { missing = l.missing, finish = l.finish, wearVersion = l.wearVersion } }
  faults.onBuy(car, l.faults)
  garage.park(g, car)
  return true, string.format('%s bought: %d CZK. Waiting at %s.', l.name, cost, to == 'hq' and 'HQ' or 'home'), cost
end

return M

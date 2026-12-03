-- New-car dealerships: real brands to BeamNG makes, each dealer's stock, the new-car price and a mint purchase.
local dealers = require('cargoEarth/dealers')
local garage = require('cargoEarth/garage')
local fuel = require('cargoEarth/fuel')

-- makes from the brand or the name, whole words only
local function same(a, b) return table.concat(a or {}, ',') == table.concat(b or {}, ',') end
assert(same(dealers.makes('Auto Praha', 'Škoda'), { 'ETK', 'Cherrier' }))
assert(same(dealers.makes('BMW Renocar', ''), { 'ETK' }))
assert(same(dealers.makes('Nissan Praha', ''), { 'Hirochi' }))
assert(same(dealers.makes('Fiat Centrum', ''), { 'Autobello' }))
assert(same(dealers.makes('Ferrari Praha', ''), { 'Civetta' }))
assert(same(dealers.makes('Chrysler Dodge Jeep Ram', ''), { 'Bruckell' }))
assert(same(dealers.makes('Chevrolet', ''), { 'Gavril' }))
assert(same(dealers.makes('Toyota Louda', ''), { 'Ibishu' }))
assert(same(dealers.makes('Renault Dacia Brno', nil), { 'Cherrier' }))
assert(same(dealers.makes('Ford a Kia centrum', nil), { 'Ibishu', 'Hirochi', 'Gavril', 'Soliad', 'Burnside' }))
assert(dealers.makes('Hamgasse Autohaus', nil) == nil, "'mg' only as a word")
assert(dealers.makes('Edwards Motors', nil) == nil, "'ds' only as a word")
assert(dealers.makes('Scania Truck Centre', 'Toyota', 'truck') == nil, 'truck dealers sell every make')
assert(dealers.makesText({ n = 'Auto X', dealer = 'car' }) == 'All makes')

garage.PRICE_PER_VALUE = 0.2
local configs = {
  { model = 'etk800', key = 'a', name = '844', value = 30000, brand = 'ETK', type = 'Car', bodyStyle = 'Sedan' },
  { model = 'etk800', key = 'b', name = '854t', value = 40000, brand = 'ETK', type = 'Car', bodyStyle = 'Wagon' },
  { model = 'etk800', key = 'c', name = '856x', value = 50000, brand = 'ETK', type = 'Car', bodyStyle = 'Wagon' },
  { model = 'etk800', key = 'd', name = '856ttSport', value = 60000, brand = 'ETK', type = 'Car', bodyStyle = 'Sedan' },
  { model = 'covet', key = 'base', name = 'Base', value = 12000, brand = 'Ibishu', type = 'Car', bodyStyle = 'Hatchback' },
  { model = 'van', key = 'cargo', name = 'Cargo', value = 25000, brand = 'Gavril', type = 'Car', bodyStyle = 'Van' },
  { model = 'us_semi', key = 'tc', name = 'T75', value = 90000, brand = 'Gavril', type = 'Truck', bodyStyle = 'Semi Truck' },
  { model = 'barrels', key = 'x', name = 'Barrels', value = 500, brand = 'BeamNG', type = 'Prop' },
}
local G = { configs = function() return configs end }

local etk = dealers.stock(G, { n = 'Škoda Auto Praha', dealer = 'car', brand = '' })
local orders = {}
for i = #etk, 1, -1 do if etk[i].order then table.insert(orders, 1, table.remove(etk, i)) end end
assert(#etk == 3, 'three configs of one model: cheapest, middle, dearest, got ' .. #etk)
for _, o in ipairs(etk) do assert(o.model == 'etk800' and o.kind == 'car') end
assert(#orders == 2 and orders[1].model == 'van' and orders[2].model == 'covet', 'other makes: one factory order per model')
assert(orders[2].price == 5280, 'covet: 4800 x 1.10, got ' .. orders[2].price)
assert(etk[1].key == 'a' and etk[3].key == 'd', 'cheapest first, dearest kept')
assert(etk[1].price == 30000 * 0.2 * dealers.NEW_MARKUP, 'new price: value x rate x markup ' .. etk[1].price)
local used = garage.newPrice(G, 'etk800', 'a')
assert(etk[1].price > used, 'a dealer sells above the base price')

local all = dealers.stock(G, { n = 'Autocentrum', dealer = 'car', brand = '' })
local models = {}
for _, o in ipairs(all) do models[o.model] = true end
assert(models.etk800 and models.covet and models.van and not models.us_semi and not models.barrels,
  'a car dealer: cars, SUVs and vans of every make')
local fiat = dealers.stock(G, { n = 'Fiat Centrum', dealer = 'car', brand = 'Fiat' })
assert(#fiat == #all, 'no Autobello/Civetta installed: the dealer sells every make')
for _, o in ipairs(all) do assert(not o.order, 'an all-makes dealer has everything in stock') end

local trucks = dealers.stock(G, { n = 'Truck Centre', dealer = 'truck', brand = '' })
local tm = {}
for _, o in ipairs(trucks) do tm[o.kind] = true end
assert(tm.van and tm.semi and not tm.car, 'a truck dealer: vans and trucks')
assert(trucks[#trucks].price == 90000 * 0.2 * garage.kindFactor('semi') * dealers.NEW_MARKUP, 'work price applies')

-- the helper's dealer rows (rows 7 and 8) on repair workshops; plain workshops stay workshops
local idx = fuel.index()
fuel.addArea(idx, 'a', {
  { 'od1', 50.08, 14.42, 'Škoda Auto Praha', 'g', 'Praha', 'car', 'Škoda' },
  { 'og1', 50.081, 14.42, 'Pneu servis', 'g', 'Praha' },
  { 'od2', 50.30, 14.42, 'Far Trucks', 'g', 'Mělník', 'truck', '' },
})
local near = fuel.dealers(idx, 50.0801, 14.4201, 5)
assert(#near == 1 and near[1].station.id == 'od1' and near[1].station.brand == 'Škoda', 'dealers only, within range')
assert(#fuel.dealers(idx, 50.08, 14.42, 40) == 2)
assert(fuel.nearest(idx, 50.0801, 14.4201, 'garage', 1).id == 'od1', 'a dealer still repairs cars')
assert(fuel.byId(idx, 'od2').dealer == 'truck' and fuel.byId(idx, 'nope') == nil)
local row = dealers.row(near[1].station, 0.1)
assert(row.here and row.makes == 'ETK, Cherrier' and row.town == 'Praha')
assert(not dealers.row(near[1].station, 0.2).here, 'buying only on the lot')

-- buying: mint, traded in like a used car
local spawned
local G2 = { configs = function() return configs end, spawn = function(m, k) spawned = m .. '/' .. k end,
  vehicle = function() return nil end }
local g = garage.new()
g.started = true
local career = { money = 100000 }
local offer = etk[1]
local ok, msg = dealers.buy(G2, g, career, offer, {})
assert(ok, msg)
assert(spawned == 'etk800/a' and career.money == 100000 - offer.price)
assert(g.car.km == 0 and g.car.condition == 1 and g.car.new and g.car.faults == nil and g.car.paid == offer.price)
local upkeep = require('cargoEarth/upkeep')
for id, km in pairs(upkeep.ensure(g.car)) do assert(km == 0, id .. ' is fresh on a new car') end
local poor = { money = 10 }
local g3 = garage.new()
g3.started = true
assert(not dealers.buy(G2, g3, poor, offer, {}), 'not enough money')
print('Dealers: brands to makes, stock per dealer, new prices, dealer rows and a mint purchase checked')
-- other scripts, and which dealers are listed
assert(same(dealers.makes('東京トヨタ自動車渋谷店', ''), { 'Ibishu' }))
assert(same(dealers.makes('Ауди Центр Алтуфьево', ''), { 'ETK' }), 'Cyrillic capitals')
assert(same(dealers.makes('Мерседес', ''), { 'ETK' }))
assert(same(dealers.makes('捷豹路虎4S店', ''), { 'ETK' }))
assert(same(dealers.makes('NEXA', ''), { 'Ibishu' }))
local rows = { { station = { n = 'Auto Kelly', dealer = 'car' }, km = 1 },
  { station = { n = 'BMW Renocar', dealer = 'car' }, km = 2 }, { station = { n = 'Truck Centre', dealer = 'truck' }, km = 3 } }
local listed = dealers.listable(rows)
assert(#listed == 2 and listed[1].station.n == 'BMW Renocar', 'branded car dealers and truck dealers only')
assert(#dealers.listable({ rows[1] }) == 1, 'no branded dealer in range: every dealer')
-- delivery: parked in My cars, a flat +10 % (Jan), no more for a factory order
local dp = dealers.deliveredPrice(offer)
assert(dp == math.floor(offer.price * 1.1 / 5 + 0.5) * 5 and dp > offer.price)
assert(dealers.deliveredPrice({ price = 1000, order = true }) == 1000 and dealers.deliveredPrice({ price = 1000, factory = true }) == 1000)
local gd = garage.new()
gd.started = true
local rich = { money = 100000 }
local okD, msgD = dealers.deliver(gd, rich, offer, 'hq', 3)
assert(okD, msgD)
assert(rich.money == 100000 - dp and #gd.parked == 1 and gd.parked[1].new and gd.parked[1].firm
  and gd.parked[1].km == 0, msgD)
assert(not dealers.deliver(gd, rich, offer, 'home', 1), 'no free spot')
-- trailer dealers: no cars, listed, trailers on the page
assert(#dealers.stock(G, { n = 'Schmitz Cargobull', dealer = 'trailer', brand = '' }) == 0)
assert(dealers.makesText({ n = 'X', dealer = 'trailer' }) == 'Trailers')
assert(dealers.row({ id = 't', n = 'X', dealer = 'trailer', town = '' }, 1).trailers)
assert(#dealers.listable({ { station = { n = 'Trailer Centre', dealer = 'trailer' }, km = 1 }, rows[1] }) == 1)
-- the factory: every car, van and truck, +10 %, delivered only
local fac = dealers.stock(G, dealers.FACTORY)
local fk = {}
for _, o in ipairs(fac) do fk[o.model] = true; assert(not o.order and o.factory and dealers.deliveredPrice(o) == o.price) end
assert(fk.etk800 and fk.covet and fk.van and fk.us_semi and not fk.barrels, 'the factory has every car and truck')
for _, o in ipairs(fac) do
  if o.model == 'covet' then assert(o.price == 5280, 'factory price +10 %, got ' .. o.price) end
end
local fr = dealers.row(dealers.FACTORY)
assert(fr.factory and fr.trailers and not fr.here and dealers.find(G, dealers.FACTORY, 'us_semi', 'tc'))
print('Dealers: other scripts, branded listing, delivery and the factory checked')

-- cargoEarth/dealers: new-car dealerships at real places (Jan, 2026-12-03: used cars now come with wear and faults,
-- so a dearer new car with none is worth buying). The places are the helper's car places that Overture files as a car
-- or truck dealer (row 7 'car' | 'truck', row 8 the brand); used-car lots are not dealers. A dealer sells the BeamNG
-- makes that stand in for its real brand (by the brand's home country); a dealer with no known brand sells every
-- make. Truck dealers sell vans, box trucks and tractors of any make. New cars: 0 km, no wear, no faults, at
-- NEW_MARKUP times the game's new price. Pure logic: configs come from the garage's adapter G.
local M = {}

local garage = require('cargoEarth/garage')

-- A dealer's new car costs this many times its base price (Jan, 2026-12-03: used prices stay; new is about 3x a car
-- with 100 000 km and 4x one with 200 000 km, so no maintenance for a while is not a free win). A mint used one: ~0.85.
M.NEW_MARKUP = 2.0
M.BUY_RADIUS_KM = 0.15     -- buy only on the lot (the ring)
M.RING_M = 60              -- the lot's ring on the ground
M.LIST_KM = 40             -- dealers shown within this distance
M.LIST_MAX = 8
M.PER_MODEL = 3            -- configs of one model in a dealer's stock: cheapest, middle, dearest
M.STOCK_MAX = 30
M.ORDER_MARKUP = 1.10      -- another make, ordered from the factory through this dealer
-- The factory (Jan, 2026-12-03: with delivery, no dealer nearby is needed): always on the list, every car, van and
-- truck of every make at ORDER_MARKUP, delivered home or to the HQ only, from FACTORY_KM away.
M.FACTORY_ID = 'factory'
M.FACTORY_KM = 50
M.FACTORY = { id = M.FACTORY_ID, n = 'Factory order', dealer = 'factory', brand = '', town = '' }

-- Real brand words (lower case, in the dealer's brand or name) -> the BeamNG makes that stand in for them, brand by
-- brand by what each BeamNG make is modelled on (Jan, 2026-12-03: match all major car makers):
-- Ibishu ~ Toyota, Honda, Suzuki, Daihatsu; Hirochi ~ Nissan, Mitsubishi, Subaru, Mazda; Gavril ~ GM and Ford;
-- Soliad and Burnside ~ Ford; Bruckell ~ Chrysler, Dodge; ETK ~ BMW (and German, Swedish and British luxury);
-- Cherrier ~ Renault, Peugeot, Citroën; Autobello ~ Fiat, Lancia, Alfa Romeo; Civetta ~ Italian and British supercars.
-- Brands with no counterpart go to the nearest in kind (VW group: ETK and Cherrier; Korean, Chinese, Indian and
-- Russian brands: Ibishu and Hirochi).
local IBISHU, HIROCHI, ASIA = { 'Ibishu' }, { 'Hirochi' }, { 'Ibishu', 'Hirochi' }
local GM, FORD, MOPAR, US = { 'Gavril' }, { 'Gavril', 'Soliad', 'Burnside' }, { 'Bruckell' }, { 'Gavril', 'Bruckell', 'Soliad' }
local BMW, VAG, FRENCH = { 'ETK' }, { 'ETK', 'Cherrier' }, { 'Cherrier' }
local ITALIAN, SUPERCAR = { 'Autobello' }, { 'Civetta' }
M.ORIGINS = {
  { IBISHU, { 'toyota', 'toyopet', 'lexus', 'honda', 'acura', 'suzuki', 'maruti', 'nexa', 'daihatsu', 'scion' } },
  { HIROCHI, { 'nissan', 'infiniti', 'datsun', 'mitsubishi', 'subaru', 'mazda', 'isuzu' } },
  { ASIA, { 'hyundai', 'kia', 'genesis', 'ssangyong', 'kgm', 'byd', 'mg', 'morris garages', 'geely', 'chery', 'haval',
    'great wall', 'gwm', 'nio', 'xpeng', 'li auto', 'omoda', 'jaecoo', 'exeed', 'changan', 'lynk', 'zeekr', 'leapmotor',
    'dongfeng', 'baic', 'gac', 'saic', 'wuling', 'jetour', 'hongqi', 'proton', 'perodua', 'tata',
    'mahindra', 'vinfast', 'lada', 'moskvich', 'uaz' } },
  { GM, { 'chevrolet', 'chevy', 'gmc', 'cadillac', 'buick', 'pontiac', 'holden', 'hummer' } },
  { FORD, { 'ford', 'lincoln', 'mercury' } },
  { MOPAR, { 'dodge', 'chrysler', 'jeep', 'plymouth' } },
  { US, { 'tesla', 'rivian', 'lucid', 'fisker' } },
  { BMW, { 'bmw', 'mini', 'mercedes', 'mercedes-benz', 'audi', 'porsche', 'volvo', 'polestar', 'saab', 'jaguar',
    'land rover', 'range rover', 'bentley', 'rolls-royce', 'maybach' } },
  { VAG, { 'volkswagen', 'vw', 'škoda', 'skoda', 'seat', 'cupra', 'opel', 'vauxhall', 'smart' } },
  { FRENCH, { 'renault', 'peugeot', 'citroën', 'citroen', 'dacia', 'ds', 'alpine' } },
  { ITALIAN, { 'fiat', 'abarth', 'lancia', 'alfa romeo' } },
  { SUPERCAR, { 'ferrari', 'lamborghini', 'maserati', 'mclaren', 'aston martin', 'lotus', 'pagani', 'bugatti',
    'koenigsegg' } },
}

-- Brand names in other scripts (Japanese, Russian, Chinese), found anywhere in the name: those scripts have no spaces
-- between words, so they are plain text (Cyrillic is matched in lower case). Only names that are not part of other
-- words ('宝' alone is in many names: not used).
M.LOCAL = {
  { IBISHU, { 'トヨタ', 'トヨペット', 'レクサス', 'ホンダ', 'スズキ', 'ダイハツ', 'тойота', 'лексус', 'хонда', 'сузуки',
    '丰田', '本田', '雷克萨斯', '铃木' } },
  { HIROCHI, { '日産', 'ニッサン', 'マツダ', '三菱', 'スバル', 'ниссан', 'мазда', 'мицубиси', 'субару', '日产', '马自达', '斯巴鲁' } },
  { ASIA, { 'хендэ', 'хендай', 'хёндэ', 'хундай', 'киа', 'чери', 'хавал', 'джили', 'чанган', 'лада', 'уаз', 'москвич',
    '比亚迪', '蔚来', '吉利', '长城', '哈弗', '小鹏', '现代', '起亚', '红旗' } },
  { GM, { 'シボレー', 'キャデラック', 'шевроле', 'кадиллак', '雪佛兰', '别克', '凯迪拉克' } },
  { FORD, { 'フォード', 'форд', '福特', '林肯' } },
  { MOPAR, { 'ジープ', 'джип', '吉普' } },
  { US, { 'テスラ', 'тесла', '特斯拉' } },
  { BMW, { 'メルセデス', 'ベンツ', 'アウディ', 'ポルシェ', 'ボルボ', 'ミニ', 'ジャガー', 'ランドローバー', 'ベントレー',
    'мерседес', 'ауди', 'бмв', 'порше', 'вольво', 'ягуар', 'ленд ровер', 'бентли',
    '奔驰', '宝马', '奥迪', '保时捷', '沃尔沃', '捷豹', '路虎', '宾利' } },
  { VAG, { 'フォルクスワーゲン', 'фольксваген', 'шкода', 'опель', '大众', '斯柯达' } },
  { FRENCH, { 'プジョー', 'ルノー', 'シトロエン', 'рено', 'пежо', 'ситроен', '标致', '雪铁龙', '雷诺' } },
  { ITALIAN, { 'フィアット', 'アルファロメオ', 'фиат', '菲亚特' } },
  { SUPERCAR, { 'フェラーリ', 'ランボルギーニ', 'マセラティ', 'феррари', '法拉利', '玛莎拉蒂', '兰博基尼' } },
}

-- Cyrillic capitals to lower case (UTF-8: А-П -> а-п, Р-Я -> р-я)
local function lowerCyrillic(text)
  return (text:gsub('\208([\144-\175])', function(c)
    local b = c:byte()
    if b < 160 then return '\208' .. string.char(b + 32) end
    return '\209' .. string.char(b - 32)
  end))
end

M.CAR_KINDS = { car = true, suv = true, van = true }
M.TRUCK_KINDS = { van = true, rigid = true, semi = true }

local UPPER = { ['Š'] = 'š', ['Ë'] = 'ë', ['Č'] = 'č', ['Ř'] = 'ř', ['Ž'] = 'ž', ['É'] = 'é' }
local function escape(s) return (s:gsub('[%^%$%(%)%%%.%[%]%*%+%-%?]', '%%%0')) end
local function hasWord(text, word)
  -- whole words only ('mg' not in 'Hamgasse', 'ds' not in 'Edwards'); letters outside ASCII count as letters
  local p = '%f[%w\128-\255]' .. escape(word) .. '%f[^%w\128-\255]'
  return text:find(p) ~= nil
end

-- The BeamNG makes a dealer sells ({ 'ETK', ... }), nil when it sells every make (no brand known, or a truck dealer).
function M.makes(name, brand, kind)
  if kind == 'truck' or kind == 'trailer' then return nil end
  local text = (' ' .. tostring(brand or '') .. ' ' .. tostring(name or '') .. ' '):lower()
  for up, low in pairs(UPPER) do text = text:gsub(up, low) end   -- (Lua lowers ASCII only: 'Škoda', 'CITROËN')
  text = lowerCyrillic(text)
  local set, list = {}, {}
  local function add(makes)
    for _, make in ipairs(makes) do
      if not set[make] then set[make], list[#list + 1] = true, make end
    end
  end
  for _, o in ipairs(M.ORIGINS) do
    for _, word in ipairs(o[2]) do
      if hasWord(text, word) then add(o[1]) break end
    end
  end
  for _, o in ipairs(M.LOCAL) do
    for _, word in ipairs(o[2]) do
      if text:find(word, 1, true) then add(o[1]) break end
    end
  end
  return #list > 0 and list or nil
end

-- Which dealers the phone lists (rows { station, km }, nearest first). A car dealer with no known brand is mostly a
-- used-car lot, a parts shop or a rental (Overture files them all as car dealers: the 2026-12-03 check of 12 cities
-- found 50-80 % of "car dealers" without a brand), so only branded car dealers and truck dealers are listed, unless
-- there is none in range: then every dealer is (a rural area still gets new cars).
function M.listable(rows)
  local branded = {}
  for _, row in ipairs(rows) do
    local s = row.station
    if s.dealer ~= 'car' or M.makes(s.n, s.brand, s.dealer) then branded[#branded + 1] = row end
  end
  return #branded > 0 and branded or rows
end

-- A dealer's stock: { { model, key, name, kind, price } } cheapest first. place = { n, dealer = 'car'|'truck', brand }.
-- When the dealer's makes have nothing installed, it sells every make (a brand's stand-ins could be a removed mod).
function M.stock(G, place)
  if place.dealer == 'trailer' then return {} end   -- trailers only (Garage > Trailers' new ones)
  local factory = place.dealer == 'factory'
  local kinds = place.dealer == 'truck' and M.TRUCK_KINDS or M.CAR_KINDS
  if factory then
    kinds = {}
    for k in pairs(M.CAR_KINDS) do kinds[k] = true end
    for k in pairs(M.TRUCK_KINDS) do kinds[k] = true end
  end
  local makes = M.makes(place.n, place.brand, place.dealer)
  local function collect(makeSet)
    local byModel, order = {}, {}
    for kind, list in pairs(garage.kindPools(G)) do
      if kinds[kind] then
        for _, c in ipairs(list) do
          if not makeSet or makeSet[tostring(c.brand or ''):lower()] then
            if not byModel[c.model] then byModel[c.model], order[#order + 1] = {}, c.model end
            table.insert(byModel[c.model], { c = c, kind = kind })
          end
        end
      end
    end
    local out = {}
    table.sort(order)
    for _, model in ipairs(order) do
      local list = byModel[model]
      table.sort(list, function(a, b)
        local va, vb = garage.configValue(a.c), garage.configValue(b.c)
        if va ~= vb then return va < vb end
        return a.c.key < b.c.key
      end)
      local picks, seen = {}, {}
      for _, i in ipairs({ 1, math.floor((#list + 1) / 2), #list }) do
        if #picks < M.PER_MODEL and list[i] and not seen[i] then seen[i], picks[#picks + 1] = true, list[i] end
      end
      for _, p in ipairs(picks) do out[#out + 1] = p end
    end
    return out
  end
  local picks
  if makes then
    local set = {}
    for _, m in ipairs(makes) do set[m:lower()] = true end
    picks = collect(set)
  end
  local all = not picks or #picks == 0
  if all then picks = collect(nil) end
  local out = {}
  for _, p in ipairs(picks) do
    local c = p.c
    local price = M.price(c, p.kind)
    if factory then price = math.floor(price * M.ORDER_MARKUP / 5 + 0.5) * 5 end
    out[#out + 1] = { model = c.model, key = c.key, kind = p.kind, brand = c.brand,
      name = (c.brand and (c.brand .. ' ') or '') .. (c.name or c.key), price = price }
  end
  local function byPrice(a, b)
    if a.price ~= b.price then return a.price < b.price end
    return (a.model .. a.key) < (b.model .. b.key)
  end
  table.sort(out, byPrice)
  if factory then return out end   -- (the whole catalogue: the phone filters it by kind)
  while #out > M.STOCK_MAX do table.remove(out) end
  -- other makes as factory orders (Jan, 2026-12-03: a town without, say, an Italian dealer still gets every make):
  -- ORDER_MARKUP dearer, the same way of getting it (on the lot or delivered)
  if not all then
    local own, orders = {}, {}
    for _, o in ipairs(out) do own[o.model] = true end
    for _, p in ipairs(collect(nil)) do   -- (cheapest first within a model: one entry per model, its cheapest)
      local c = p.c
      if not own[c.model] then
        own[c.model] = true
        orders[#orders + 1] = { model = c.model, key = c.key, kind = p.kind, brand = c.brand, order = true,
          name = (c.brand and (c.brand .. ' ') or '') .. (c.name or c.key),
          price = math.floor(M.price(c, p.kind) * M.ORDER_MARKUP / 5 + 0.5) * 5 }
      end
    end
    table.sort(orders, byPrice)
    for _, o in ipairs(orders) do out[#out + 1] = o end
  end
  return out, (not all) and makes or nil
end

function M.price(c, kind)
  local value = garage.configValue(c) or 0
  local x = value * garage.PRICE_PER_VALUE * garage.kindFactor(kind) * M.NEW_MARKUP
  return math.max(garage.MIN_CAR_PRICE, math.floor(x / 5 + 0.5) * 5)
end

-- A dealer for the phone's list.
function M.row(s, km)
  if s.dealer == 'factory' then
    return { id = s.id, name = s.n, makes = M.makesText(s), factory = true, trailers = true }
  end
  return { id = s.id, name = s.n, town = s.town ~= '' and s.town or nil, km = math.floor(km * 10 + 0.5) / 10,
    makes = M.makesText(s), truck = s.dealer == 'truck' or nil, here = km <= M.BUY_RADIUS_KM or nil,
    trailers = (s.dealer == 'truck' or s.dealer == 'trailer') or nil }
end

-- One stock entry by model and key, or nil.
function M.find(G, place, model, key)
  for _, o in ipairs((M.stock(G, place))) do
    if o.model == model and o.key == key then return o end
  end
end

-- What the phone shows of a dealer's makes: 'ETK', 'Ibishu, Hirochi', 'All makes'.
function M.makesText(place)
  if place.dealer == 'truck' then return 'Vans, trucks, trailers' end
  if place.dealer == 'trailer' then return 'Trailers' end
  if place.dealer == 'factory' then return 'Every make, delivered' end
  local makes = M.makes(place.n, place.brand, place.dealer)
  return makes and table.concat(makes, ', ') or 'All makes'
end

-- Buys a new car at the dealer (core checks you are on the lot). Same as a used one, but mint: 0 km, condition 1,
-- no faults, every service item fresh. Returns ok, message, cost.
function M.buy(G, g, career, offer, opts)
  local ok, msg, cost = garage.buyCar(G, g, career, { model = offer.model, key = offer.key, name = offer.name,
    price = offer.price, km = 0, condition = 1 }, opts)
  if ok and g.car then
    g.car.new = true
    g.car.faults = nil
    g.car.service = nil   -- upkeep.ensure makes it: a car with 0 km and condition 1 has every item fresh
  end
  return ok, msg, cost
end

-- Delivery to home or the HQ (Jan, 2026-12-03): order from anywhere, the car waits in My cars there. The fee follows
-- the tow's rule: a call-out plus a rate per road km (straight km x ROAD_FACTOR).
M.DELIVERY_BASE, M.DELIVERY_PER_KM, M.ROAD_FACTOR = 200, 20, 1.3
function M.deliveryFee(km)
  return math.floor((M.DELIVERY_BASE + M.DELIVERY_PER_KM * (tonumber(km) or 0) * M.ROAD_FACTOR) / 5 + 0.5) * 5
end

-- to: 'home' | 'hq'; km: straight km from the dealer; limit: how many cars may be owned. Returns ok, message, cost.
function M.deliver(g, career, offer, to, km, limit)
  if (g.debt or 0) > 0 then return false, 'Pay your debt first.' end
  if g.pendingUsed then return false, 'Wait for your car to finish loading its parts.' end
  if garage.ownedCount(g) >= limit then
    return false, to == 'hq' and 'Every bay is taken.' or 'Garage full.'
  end
  local fee = M.deliveryFee(km)
  local cost = offer.price + fee
  if (career.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed)', cost) end
  career.money = career.money - cost
  garage.park(g, { model = offer.model, key = offer.key, name = offer.name, km = 0, condition = 1, paid = offer.price,
    new = true, firm = to == 'hq' or nil, fuel = { start = 1 } })
  return true, string.format('%s bought for %d CZK + %d CZK delivery. Waiting at %s.', offer.name, offer.price, fee,
    to == 'hq' and 'HQ' or 'home'), cost
end

return M

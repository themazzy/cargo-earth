-- cargoEarth/rigs: your own trailers in the game (the rules are cargoEarth/trailerpool). Taking one out at home or at
-- the headquarters, parking it, leaving it anywhere and taking it again there, its wear and damage, and the phone's
-- Trailers page. core passes itself in (core.state() is its state table).
local pool = require('cargoEarth/trailerpool')
local trailers = require('cargoEarth/trailers')
local home = require('cargoEarth/home')
local firm = require('cargoEarth/firm')
local jobs = require('cargoEarth/jobs')
local upkeep = require('cargoEarth/upkeep')
local garage = require('cargoEarth/garage')
local tow = require('cargoEarth/tow')
local haul = require('cargoEarth/haul')
local earth = require('cargoEarth/earth')
local economy = require('cargoEarth/economy')
local damage = require('cargoEarth/damage')
local M = {}

M.LEAVE_M = 300     -- a trailer standing unhitched this far behind is stored where it was left
M.MARKET_EVERY_S = 30
local last = {}     -- [pool id] = last damage number read (this session)
-- Trailers like cars (issue #241): dents kept in a snapshot, breakdowns on the trailer itself. Per trailer, this
-- session: { vid, fresh (spawned, reset or mended: its dents and breakdown go back on), seen (since when), skip (parts
-- left new), quiet (damage read again from then), snapAt (a snapshot is taken then) }.
local live = {}
local clock = 0
local breakdownFixed   -- (below)
local stowing = {}   -- trailer id -> a stow whose capture failed: { vid, at, retry, gone } (M.stow)
M.STOW_RETRY_S = 2

-- Keep a trailer's dents now; when it fails (or times out) it stays pending and is tried again a bit later (Codex).
local function keep(core, vid, t, l)
  l.capturing = true
  local function done(ok)
    l.capturing = nil
    if not ok and not l.snapAt and live[t.id] == l then l.snapAt = clock + M.SNAP_AFTER_S end
  end
  if not damage.captureTrailerFresh(core.G, vid, t, done, function() return not l.fresh end) then done(false) end
end
M.SNAP_AFTER_S = 3        -- a snapshot this long after the last new damage
M.SETTLE_S = 1            -- after a spawn or reset, the dents go back on this long after the trailer is on the hitch
M.SETTLE_MAX_S = 5        -- ...or this long after it appeared, hitched or not
M.QUIET_S = 3             -- damage from putting the dents back is not new damage
M.TYRE_WORDS = { 'tire', 'tyre', 'wheel', 'hub' }
M.TOW_SHARE = 0.5         -- a tow with your trailer along costs this much more
M.REPAIR_MIN, M.REPAIR_PER_MIN, M.REPAIR_MAX = 20, 60, 120   -- body work: 20 min + 1 min per 60 CZK, at most 2 h

local function round5(x) return math.floor(x / 5 + 0.5) * 5 end

local function pose()
  return earth.status() == 'ok' and earth.pose() or nil
end

local function playerId(core) return core.G.playerId and core.G.playerId() or -1 end

-- A pintle hook among the vehicle's parts (drawbar trailers; the game's couplers decide in the end).
function M.hasPintle(vehicle)
  for _, part in pairs(type(vehicle) == 'table' and vehicle.slotPartMap or {}) do
    local name = type(part) == 'string' and part:lower() or ''
    if name:find('pintle', 1, true) and not name:find('delete', 1, true) and not name:find('cover', 1, true) then return true end
  end
  return false
end

-- What the player's vehicle can pull: { semi = fifth wheel, hitch = a tow hitch, pintle = a pintle hook }, and the vehicle.
local function rigOf(core)
  local v = core.G.vehicle and core.G.vehicle()
  if not v then return {}, nil end
  local tier = haul.carrier(v)
  if tier == 'semi' then return { semi = true }, v end
  return { hitch = tow.hasHitch(v) or nil, pintle = (tier == 'rigid' and M.hasPintle(v)) or nil }, v
end
M.rigOf = rigOf

-- Your trailer that is on the player's hitch now: the pool row, its catalogue entry and vehicle id. nil when none.
function M.coupled(core)
  local S = core.state()
  for _, t in ipairs(pool.list(S.career)) do
    if t.place == 'out' and trailers.poolCoupled(t.id, playerId(core)) then
      return { t = t, entry = pool.entry(t), vid = trailers.poolVid(t.id), id = t.id, bulk = t.bulk }
    end
  end
end

-- Where the player stands: at home, at the headquarters, or neither.
local function where(c, p)
  if p and home.near(c, p) then return 'home' end
  if p and firm.atHq(c, p) then return 'hq' end
end

-- Where a fetched trailer is brought: home or the headquarters yard (pool.homeFor). nil when neither.
function M.spotPoint(c, place)
  if place == 'home' then return c.home and c.home.g end
  if place == 'hq' then return c.firm and c.firm.hq and c.firm.hq.g end
end

local function canPull(rig, e) return type(rig) == 'table' and rig[e.pulls] == true end

local NEEDS = { semi = 'Needs a tractor', hitch = 'Needs a tow hitch', pintle = 'Needs a box truck with a pintle hook' }
local function needsText(e) return NEEDS[e.pulls] or 'Needs a tow hitch' end

-- The config a trailer is spawned with: its stock load on it when it carries one (t.load), else empty.
function M.configOf(t, e, bulk)
  local opt = t.load and pool.loadOptions(e, t.load.cargo)[t.load.n]
  if opt then return pool.loadConfig(e, opt, jsonReadFile) end
  return pool.config(e, jsonReadFile, bulk)
end

-- Put the stock load on the trailer on your hitch, or take it off (n nil): the trailer is spawned again in its loaded
-- (or empty) stock config and coupled. True, or false and why. The job waits until it is on the hitch again.
function M.swapLoad(core, t, cargoId, n)
  -- dents not kept yet are saved first: the trailer is replaced (Codex). 'wait' until they are.
  local l, old = live[t.id], trailers.poolVid(t.id)
  if old and l and l.vid == old and not l.fresh and (l.snapAt or l.capturing) then
    if l.capturing then return false, 'wait' end
    l.snapAt = nil
    keep(core, old, t, l)
    if l.capturing then return false, 'wait' end
    -- it failed: the dents stay pending (tried again soon) and the trailer is not replaced (Codex)
    if l.snapAt then return false, 'Trailer damage could not be saved. Try again in a moment.' end
  end
  local e = pool.entry(t)
  if not e then return false, 'Unknown trailer.' end
  local opt = n and pool.loadOptions(e, cargoId)[n]
  if n and not opt then return false, 'This trailer cannot take that load.' end
  local was = t.load
  t.load = opt and { cargo = cargoId, n = n } or nil
  local model, config = M.configOf(t, e, t.bulk)
  local ok, why = trailers.takePool(t.id, model, config, nil, e.len, true)
  if not ok then t.load = was return false, tostring(why) end
  last[t.id] = nil   -- a new vehicle: its damage number starts again
  return true
end

-- Take a parked (or left) trailer: spawned behind you and put on your hitch.
local function takeOut(core, t, bulk)
  local S, c = core.state(), core.state().career
  local e = pool.entry(t)
  local p = pose()
  -- the trailer a job in progress needs (after a reload it stands where it was): it may be taken again
  local forJob = S.job and S.job.haul and S.job.haul.pool == t.id
  if S.job and not forJob then return false, 'Finish your current job first.' end
  if c.employment then return false, 'Company work uses the company\'s trailer.' end
  if p and (p.speed or 0) > core.STOP_SPEED then return false, 'Stop first.' end
  if t.place == 'home' and where(c, p) ~= 'home' then return false, 'Drive home to take it out.' end
  if t.place == 'hq' and where(c, p) ~= 'hq' then return false, 'Drive to your headquarters to take it out.' end
  if t.place == 'left' then
    local km = p and t.at and jobs.km(p.lat, p.lon, t.at.g[1], t.at.g[2])
    if not km or km * 1000 > pool.NEAR_M then return false, 'Drive to where it stands first: ' .. (t.at and t.at.n or 'unknown') .. '.' end
  end
  if t.place == 'driver' then return false, 'A hired driver has it.' end
  if t.place == 'out' then return false, 'It is already out.' end
  -- still being put away (its dents are being kept): taking it out now would lose them (Codex)
  if stowing[t.id] then return false, 'Still putting it away. Try again in a moment.' end
  local rig = rigOf(core)
  if not garage.inOwnCar(core.G, S.career.garage) then return false, 'Sit in your own vehicle first.' end
  if not canPull(rig, e) then return false, 'This trailer ' .. needsText(e):lower() .. '.' end
  for _, other in ipairs(pool.list(c)) do
    if other.place == 'out' and trailers.poolCoupled(other.id, playerId(core)) then return false, 'Park the trailer you have first.' end
  end
  if forJob then bulk = S.job.haul.bulk end   -- the job's own layout (boxes or bulk boxes), whatever was pressed
  bulk = bulk and e.bulk or nil
  local model, config = M.configOf(t, e, bulk)
  local ok, why = trailers.takePool(t.id, model, config, e.tow, e.len)
  if not ok then return false, 'Could not get the trailer out: ' .. tostring(why) end
  t.from, t.place, t.bulk = t.place, 'out', bulk
  if p then t.at = { n = t.at and t.at.n or 'Out with you', g = { p.lat, p.lon } } end
  last[t.id] = nil
  if not forJob then
    S.offers, S.offerStats, S.offeredAt, S.phone.incoming = {}, nil, { lat = 0, lon = 0 }, nil
    S.trailerOffersWait = true   -- offers again once it is on the hitch (core.trailerOffersTick)
  end
  return true, string.format('Putting your %s on the hitch%s.', t.name:lower(), bulk and ' with bulk boxes' or '')
end

-- The trailer's vehicle goes (parked, left, towed): dents not kept yet are saved first, then it is removed (Codex:
-- a tow right after a crash restored the older dents with the new bill). after: called once it is gone.
function M.stow(core, t, after)
  local vid = trailers.poolVid(t.id)
  local l = live[t.id]
  if t.dropPending then t.load, t.dropPending = nil, nil end   -- it comes out empty next time
  local function gone()
    stowing[t.id] = nil
    if l and l.vid == vid then l.capturing = nil end
    if vid == nil or trailers.poolVid(t.id) == vid then trailers.parkPool(t.id) end
    if after then after() end
  end
  if vid and l and l.vid == vid and not l.fresh and (l.snapAt or l.capturing) then
    -- only removed once its dents are kept: a failed capture is tried again in a moment (Codex)
    local function try()
      l.snapAt, l.capturing = nil, true   -- a pause meanwhile waits for it (it may already count as parked)
      local function done(ok)
        if ok then gone() return end
        l.capturing, l.snapAt = nil, clock   -- pending, so a pause tries it too
        stowing[t.id] = { vid = vid, at = clock + M.STOW_RETRY_S, retry = try, gone = gone }
      end
      if not damage.captureTrailerFresh(core.G, vid, t, done, function() return not l.fresh end) then done(false) end
    end
    stowing[t.id] = { busy = true }
    try()
    return
  end
  gone()
end

-- Before a pause: every trailer out with dents not kept yet is saved; done() once all are (or failed). Returns
-- whether any was pending (Codex: a pause right after a crash kept the new bill with the old dents).
function M.flush(core, done)
  local S = core.state()
  local list = {}
  for _, t in ipairs(pool.list(S.career)) do
    -- not only those out: one just parked or left is still in the world until its dents are kept (Codex)
    local l, vid = live[t.id], trailers.poolVid(t.id)
    if vid and l and l.vid == vid and not l.fresh and (l.snapAt or l.capturing) then list[#list + 1] = { t = t, vid = vid, l = l } end
  end
  if #list == 0 then return false end
  local left, called, allOk = #list, false, true
  for _, x in ipairs(list) do
    x.l.snapAt = nil
    local function one(ok)
      -- put away meanwhile (its stow kept the dents first): nothing left to keep
      if not ok and trailers.poolVid(x.t.id) ~= x.vid then ok = true end
      if not ok then
        allOk = false
        if live[x.t.id] == x.l then x.l.snapAt = clock end   -- keep it pending, try again later
      end
      left = left - 1
      if left == 0 and not called then called = true done(allOk) end
    end
    if not damage.captureTrailerFresh(core.G, x.vid, x.t, one, function() return not x.l.fresh end) then one(false) end
  end
  return true
end

-- Park the trailer that is out: at home or at the headquarters (where you stand), into a free spot.
local function park(core, t)
  local S, c = core.state(), core.state().career
  if t.place ~= 'out' then return false, 'It is not out with you.' end
  local vid = trailers.poolVid(t.id)
  if S.job and ((S.job.haul and S.job.haul.pool == t.id) or (vid and trailers.id() == vid)) then
    return false, 'Your job is using it. Finish the job first.'
  end
  local at = where(c, pose())
  if not at then return false, 'Drive home (or to your headquarters) to park it.' end
  local h, hq = pool.spots(c, home)
  local n = 0
  for _, o in ipairs(pool.list(c)) do if o ~= t and o.place == at then n = n + 1 end end
  if n >= (at == 'home' and h or hq) then return false, 'No free trailer spot here.' end
  M.stow(core, t)
  t.place, t.at, t.from = at, nil, nil
  return true, string.format('%s parked %s.', t.name, at == 'home' and 'at home' or 'at the headquarters')
end

-- Store a trailer that is out where it stands (it was unhitched and left behind).
local function leave(core, t, p)
  M.stow(core, t)
  local c = core.state().career
  local at = p and where(c, p)
  if at and pool.homeFor(c, home) then
    t.place, t.at = at, nil
    return
  end
  t.place = 'left'
  if not (t.at and t.at.g) then t.at = { n = 'Where you left it', g = p and { p.lat, p.lon } or { 0, 0 } } end
  if t.at.n == 'Out with you' then t.at.n = 'Where you left it' end
end

-- Track wear and damage of the trailer on your hitch, and store trailers left behind. Called every frame.
function M.tick(core, dt)
  local S = core.state()
  local c = S.career
  if not (c and c.trailers) or S.pendingCareer then return end
  clock = clock + math.max(0, dt or 0)
  M.retakeTick(core)
  -- a parked, left or towed trailer whose dents could not be kept yet: try again (gone already: nothing to keep)
  for id, w in pairs(stowing) do
    if w.busy then   -- its capture is on its way
    elseif trailers.poolVid(id) ~= w.vid then stowing[id] = nil w.gone()
    elseif clock >= w.at then w.busy = true w.retry() end
  end
  local p = pose()
  local pid = playerId(core)
  for _, t in ipairs(c.trailers.list or {}) do
    if t.place == 'out' then
      local vid = trailers.poolVid(t.id)
      if not vid then
        -- gone (the game removed it, a reload): it stays where it was last seen
        leave(core, t, nil)
      else
        local on = trailers.coupledIds(pid, vid)
        local dist = trailers.poolDistance(t.id)
        if on and p then
          t.at = t.at or {}
          t.at.g = { p.lat, p.lon }
          local km = (p.speed or 0) * dt / 1000
          if km > 0 then
            t.km = (t.km or 0) + km
            upkeep.wear(t, km)
            S.trailerWearKm = (S.trailerWearKm or 0) + km
            if S.trailerWearKm >= 1 then
              local chance, wornKm = upkeep.chance(t, S.trailerWearKm), S.trailerWearKm
              S.trailerWearKm = 0
              -- the breakdown happens on the trailer: a flat tyre or a failed brake, until it is fixed
              if not t.breakdown and chance > 0 and core.random() < chance then
                local failure = upkeep.breakdown(t, core.random)
                if failure then
                  t.breakdown = failure
                  M.applyBreakdown(core, t, vid)
                  S.phone.trailerBrokeHidden = nil
                  core.sayText('Trailer: ' .. failure.text, 8)
                end
              elseif t.breakdown then
                -- each wheel left has its own chance: ignored, more of them go (Jan)
                local b = upkeep.normalize(t.breakdown)
                local one = b and upkeep.itemChance(t, b.id, wornKm) or 0
                local went = 0
                -- the trailer's own wheel count, not a guess by its size (Codex review)
                if not t.wheelCount and core.G.wheelCount then
                  local okW, n = pcall(core.G.wheelCount, vid)
                  if okW and n then t.wheelCount = n end
                end
                for _ = #upkeep.wheelsOf(b) + 1, upkeep.maxWheels(t) do
                  if one > 0 and core.random() < one and upkeep.moreWheel(t, b) then went = went + 1 end
                end
                if went > 0 then
                  M.applyBreakdown(core, t, vid)
                  S.phone.trailerBrokeHidden = nil
                  core.sayText(b.id == 'tyres' and 'Trailer: another worn tyre burst.' or 'Trailer: another worn brake failed.', 8)
                end
              end
            end
          end
        elseif dist and dist > M.LEAVE_M and not (S.job and ((S.job.haul and S.job.haul.pool == t.id) or trailers.id() == vid)) then
          leave(core, t, p and { lat = t.at and t.at.g and t.at.g[1] or p.lat, lon = t.at and t.at.g and t.at.g[2] or p.lon })
          core.sayText(string.format('Your %s stays %s.', t.name:lower(), t.place == 'left' and 'where you left it' or
            (t.place == 'home' and 'at home' or 'at the headquarters')), 5)
        end
        -- a new vehicle (taken out, a load swap) or a reset: its dents and breakdown go back on
        local l = live[t.id]
        if not l or l.vid ~= vid then
          l = { vid = vid, fresh = true, seen = clock }
          live[t.id] = l
        end
        if l.fresh then M.settle(core, t, vid, l, on) end
        -- a new tyre still waiting for its dents to be kept first
        if t.tyreMendDue and not l.fresh and not l.capturing and clock >= (t.tyreMendAt or 0) then
          breakdownFixed(core, t, { id = 'tyres' })
        end
        -- crash damage: repairs owed, like a car's (capped at half its value)
        local dmg = trailers.poolDamage(t.id)
        if l.fresh or (l.quiet and clock < l.quiet) then
          last[t.id] = nil   -- the dents going back on are not new damage
        elseif dmg then
          local before = last[t.id]
          last[t.id] = dmg
          if before and dmg > before then
            -- kept unrounded, so many small scrapes add up as one big knock would
            t.damageOwed = (tonumber(t.damageOwed) or t.repair or 0) + (dmg - before) * garage.REPAIR_PER_DAMAGE
            t.repair = math.min(round5(pool.value(t) * garage.REPAIR_CAP), round5(t.damageOwed))
            -- kept at once (a reset right after the crash would erase it, Codex), and again once it has settled
            if not l.capturing then keep(core, vid, t, l) end
            l.snapAt = clock + M.SNAP_AFTER_S
          end
        end
        -- a load taken off a cancelled job, waiting for the dents to be kept first
        if t.dropPending and not l.capturing and not l.snapAt then
          local ok, why = M.swapLoad(core, t, nil, nil)
          if why ~= 'wait' then t.dropPending = nil if not ok then t.load = nil end end
        end
        -- the dents are kept (a snapshot), so the trailer keeps them when it is taken out again
        -- (not while one is on its way: it may predate the latest knock, so this one waits and goes after it, Codex)
        if l.snapAt and clock >= l.snapAt and not l.fresh and not l.capturing then
          l.snapAt = nil
          keep(core, vid, t, l)
        end
      end
    end
  end
  -- the used trailer market ages with play time
  S.trailerMarketT = (S.trailerMarketT or 0) + dt
  if S.trailerMarketT >= M.MARKET_EVERY_S then
    pool.marketTick(c, S.trailerMarketT / 60, core.random, M.sellers(core, p))
    S.trailerMarketT = 0
  end
end

-- After a career is loaded: the trailers that were out are where they were last seen.
function M.onLoad(c)
  trailers.clearPool()   -- none of another career's (or this one's last session's) trailers stay in the world
  pool.restore(c)
  for _, t in ipairs(c.trailers.list) do
    if t.place == 'out' then
      if t.at and t.at.g then t.place = 'left' t.at.n = t.at.n == 'Out with you' and 'Where you left it' or t.at.n
      else t.place = 'home' end
    elseif t.place == 'driver' then t.place = 'hq' end
  end
  last, live = {}, {}
end

-- Yards near the player that sell used trailers: real workplaces from the freight index (anywhere on Earth).
function M.sellers(core, p)
  local S = core.state()
  if not (p and S.idx) then return nil end
  local near = {}
  for _, d in ipairs(S.idx.depots or {}) do
    if d.g and d.n and jobs.inBox(p.lat, p.lon, d.g, 30) then
      local k = jobs.km(p.lat, p.lon, d.g[1], d.g[2])
      if k <= 30 then near[#near + 1] = { n = d.n, g = { d.g[1], d.g[2] }, k = k } end
    end
  end
  table.sort(near, function(a, b) return a.k < b.k end)
  local out = {}
  for i = 1, math.min(8, #near) do out[i] = { n = near[i].n, g = near[i].g } end
  return out
end

-- The service spot for a trailer: on your hitch where cars are serviced, or parked at home or the headquarters.
local function serviceFactor(core, t)
  local c = core.state().career
  if t.place == 'home' then return home.has(c, 'workshop') and home.roomById.workshop.factor or 1, 'at home' end
  if t.place == 'hq' then return firm.value(c, 'workshop') or 1, 'at the headquarters' end
  if t.place == 'out' and trailers.poolCoupled(t.id, playerId(core)) then
    local spot, factor = core.serviceSpot()
    if spot then return factor, spot end
  end
end

-- ===== Trailers like cars (issue #241): breakdowns on the trailer, dents kept, repairs where cars are repaired =====

-- The breakdown's effect on the trailer standing in the game: a flat tyre or a failed brake.
function M.applyBreakdown(core, t, vid)
  local b = upkeep.normalize(t.breakdown)
  vid = vid or trailers.poolVid(t.id)
  if not b or not vid or not core.G.breakdownApply then return false end
  if b.id ~= 'tyres' and b.id ~= 'brakes' then return false end
  local ok = true
  for _, w in ipairs(upkeep.wheelsOf(b)) do ok = pcall(core.G.breakdownApply, b.id, w, upkeep.BRAKE_LEFT, vid) and ok end
  return ok
end

-- A trailer just spawned, reset or mended: once it is on the hitch (or after a while anyway) its saved dents go back
-- on (but for the parts just mended), then its breakdown. Called every frame while l.fresh.
function M.settle(core, t, vid, l, on)
  if l.busy or (l.retryAt and clock < l.retryAt) then return end
  if on then l.on = l.on or clock end
  local ready = (l.on and clock - l.on >= M.SETTLE_S) or clock - l.seen >= M.SETTLE_MAX_S
  if not ready then return end
  local function done(ok)
    if live[t.id] ~= l then return end
    if ok == false then   -- the dents did not go back on: try again, never keep this undented shape (Codex)
      l.busy, l.retryAt = nil, clock + M.STOW_RETRY_S
      return
    end
    local skipped = l.skip
    l.fresh, l.busy, l.skip, l.on, l.quiet, l.retryAt = false, nil, nil, nil, clock + M.QUIET_S, nil
    -- the mended parts stay new from now on: the trailer as it is now becomes its kept shape (Codex)
    if skipped then l.snapAt = clock + M.QUIET_S end
    M.applyBreakdown(core, t, vid)
    -- putting the dents back may have let go of the hitch
    if not trailers.poolCoupled(t.id, playerId(core)) and (trailers.poolDistance(t.id) or 999) <= trailers.NEAR_M then
      trailers.hitchPool(t.id)
    end
  end
  if (t.repair or 0) > 0 and type(t.physicalDamage) == 'table' then
    l.busy = true
    l.skip = l.skip or t.restoreSkip
    if damage.restoreTrailer(core.G, vid, t, done, l.skip) then return end
    done(false)
    return
  end
  done()
end

-- A reset (R, recover, Unstuck) puts the trailer back as new in the game: its dents and breakdown go back on.
function M.onReset(core, vid)
  for _, l in pairs(live) do
    -- the settled capture would keep the reset shape: the one taken at the crash stands
    if l.vid == vid then l.fresh, l.seen, l.on, l.busy, l.snapAt = true, clock, nil, nil, nil end
  end
end

-- The breakdown is fixed: the brake brakes again; a new tyre (the game mends a flat only with a repair, so the
-- trailer is mended in place and its dents put back on but for the tyres).
function breakdownFixed(core, t, failure)
  local vid = trailers.poolVid(t.id)
  t.tyreFixDue = nil   -- (the car's flag: a trailer's tyre is mended here)
  if not vid then
    -- parked: its kept dents hold the flat, so the tyres stay new when it comes out again (Codex)
    if failure.id == 'tyres' and type(t.physicalDamage) == 'table' then t.restoreSkip = M.TYRE_WORDS end
    return
  end
  if failure.id == 'brakes' and core.G.breakdownApply then
    pcall(core.G.breakdownApply, 'brakesOk', 0, 1, vid)
  elseif failure.id == 'tyres' and core.G.repair then
    local l = live[t.id] or { vid = vid }
    live[t.id] = l
    local function mend()
      -- the game refused: still due, tried again from the tick (Codex)
      if not pcall(core.G.repair, vid) then t.tyreMendDue, t.tyreMendAt = true, clock + M.STOW_RETRY_S return end
      t.tyreMendDue, t.tyreMendAt = nil, nil
      l.fresh, l.seen, l.on, l.busy, l.skip = true, clock, nil, nil, M.TYRE_WORDS
      -- kept with the trailer until a new snapshot replaces the one with the flat (reset, tow, taken out again)
      t.restoreSkip = M.TYRE_WORDS
    end
    -- the latest dents first (a snapshot), so the new tyre is all that is mended; only once they are kept (a failed
    -- capture is tried again from the tick, Codex)
    if (t.repair or 0) <= 0 then mend() return end
    -- its saved dents are not back on yet (just out, reset, a restore being retried): a capture now would keep it
    -- undented, so the tyre waits until they are (the tick, Codex)
    if l.fresh then t.tyreMendDue, t.tyreMendAt = true, clock return end
    t.tyreMendDue, t.tyreMendAt = true, clock + M.STOW_RETRY_S
    l.capturing = true   -- no retry (and no other capture of the mended shape) while this one is on its way (Codex)
    local sent = damage.captureTrailerFresh(core.G, vid, t, function(ok)
      l.capturing = nil
      if ok then mend() else t.tyreMendAt = clock + M.STOW_RETRY_S end
    end)
    if not sent then l.capturing = nil end
  end
end

-- What is wrong with the trailer on your hitch, for the Garage's What's wrong card and the phone: nil when nothing.
-- { id, name, rows = { { id, name, cause } }, roadside = { cost, min }, repair = { cost, min, away } }
function M.fixInfo(core)
  local r = M.coupled(core)
  if not r then return nil end
  local t = r.t
  local b = upkeep.normalize(t.breakdown)
  local out = { id = t.id, name = t.name, rows = {} }
  if b then
    out.rows[#out.rows + 1] = { id = 'trailer:' .. b.id, name = b.id == 'tyres' and 'Trailer tyre flat' or 'Trailer brake failed', cause = 'wear' }
    out.roadside = { cost = tonumber(b.cost) or 0, min = require('cargoEarth/repairs').ROADSIDE_MIN }
  end
  if (t.repair or 0) > 0 then
    out.rows[#out.rows + 1] = { id = 'trailer:body', name = 'Trailer body', cause = 'crash' }
    local place = core.repairPlace and core.repairPlace() or nil
    local repairs = require('cargoEarth/repairs')
    local factor = core.repairFactor(pose())
    out.repair = { cost = round5(t.repair * factor), min = M.repairMinutes(t.repair),
      away = not repairs.canHere('big', place) and repairs.whereText('big') or nil }
  end
  if #out.rows == 0 then return nil end
  out.need = out.repair and 'big' or 'small'
  return out
end

function M.repairMinutes(bill)
  return math.min(M.REPAIR_MAX, M.REPAIR_MIN + math.floor((tonumber(bill) or 0) / M.REPAIR_PER_MIN))
end

-- Roadside help for the trailer's breakdown, where it stands: paid (what the wallet cannot cover is owed), time passes.
local function roadside(core, t)
  local b = upkeep.normalize(t.breakdown)
  if not b then return false, 'Nothing to fix.' end
  if t.place ~= 'out' then return false, 'Take it out first.' end
  if core.stopped and not core.stopped() then return false, 'Stop the car.' end
  local cost = tonumber(b.cost) or 0
  local label = 'Roadside help: trailer ' .. upkeep.byId[b.id].name:lower()
  local _, owed = core.payRoadside(t, cost, label)
  upkeep.ensure(t)[b.id] = 0
  t.breakdown = nil
  core.passTime(require('cargoEarth/repairs').ROADSIDE_MIN, 'Roadside help')
  breakdownFixed(core, t, b)
  return true, string.format('%s −%d CZK%s', b.id == 'tyres' and 'Trailer tyre fixed' or 'Trailer brake fixed', cost,
    owed > 0 and string.format(' (%d to debt)', owed) or '')
end

-- Body repair: parked at home or the headquarters (their workshop does it), or on your hitch at a repair shop, home or
-- the headquarters (big work, like a car's: time passes).
local function repair(core, t)
  local c = core.state().career
  if (t.repair or 0) <= 0 then return false, 'No damage.' end
  local repairs = require('cargoEarth/repairs')
  local cost, minutes, vid
  if t.place == 'home' or t.place == 'hq' then
    cost = round5(t.repair * (serviceFactor(core, t) or 1))
  elseif t.place == 'out' and trailers.poolCoupled(t.id, playerId(core)) then
    if not repairs.canHere('big', core.repairPlace()) then return false, repairs.whereText('big') end
    if core.stopped and not core.stopped() then return false, 'Stop the car.' end
    cost, minutes, vid = round5(t.repair * core.repairFactor(pose())), M.repairMinutes(t.repair), trailers.poolVid(t.id)
  else
    return false, 'Hitch it, or park it at home.'
  end
  if (c.money or 0) < cost then return false, string.format('Not enough money (%d CZK needed).', cost) end
  if minutes then   -- on the hitch: the trailer itself must be mended before anything is paid or cleared (Codex)
    if not (vid and core.G.repair and pcall(core.G.repair, vid)) then return false, 'The repair failed. Try again.' end
    local l = live[t.id] or { vid = vid }
    live[t.id] = l
    l.fresh, l.seen, l.on, l.busy, l.skip, l.snapAt = true, clock, nil, nil, nil, nil   -- the breakdown goes back on
  end
  economy.post(c, -cost, 'trailer', economy.nextId(c, 'trailer'), 'Repair of ' .. t.name:lower())
  t.repair, t.damageOwed, t.restoreSkip = 0, nil, nil
  damage.clear(t)
  if minutes then core.passTime(minutes, 'Repair') end
  return true, string.format('%s repaired −%d CZK', t.name, cost)
end

-- A tow with your trailer on the hitch (core.towTo): it comes along and stands at the place, and goes on the hitch
-- again there. The extra it costs: TOW_SHARE of the paid tow.
function M.towExtra(core, cost)
  local r = M.coupled(core)
  if not r or trailers.id() then return 0 end
  return round5((tonumber(cost) or 0) * M.TOW_SHARE)
end
function M.towAlong(core, place)
  local r = M.coupled(core)
  if not r then return end
  local t = r.t
  t.place, t.at = 'left', { n = place.name, g = { place.g[1], place.g[2] } }
  local retake = { id = t.id, at = clock + 4, tries = 5, wait = true }
  core.state().trailerRetake = retake
  M.stow(core, t, function() retake.wait = nil end)
  return t
end
function M.retakeTick(core)
  local S = core.state()
  local r = S.trailerRetake
  if not r or clock < r.at or r.wait then return end   -- not before the stow is done: it would lose the dents (Codex)
  local t = pool.find(S.career, r.id)
  if not t or t.place ~= 'left' then S.trailerRetake = nil return end
  local ok = takeOut(core, t, t.bulk)
  r.tries = r.tries - 1
  if ok or r.tries <= 0 then
    S.trailerRetake = nil
    if not ok then core.sayText('Trailer is here. Take it from Trailers.', 6) end
  else
    r.at = clock + 2
  end
end

function M.act(core, name, a, b)
  local S = core.state()
  local c = S.career
  pool.restore(c)
  local debt = (c.garage and c.garage.debt) or 0
  local ok, msg = false, 'Unknown action'
  if not (c.garage and c.garage.started) then return false, 'Trailers are part of the career.' end
  if name == 'buyNew' then ok, msg = pool.buyNew(c, a, home, debt)
  elseif name == 'buyUsed' then ok, msg = pool.buyUsed(c, a, home, debt)
  else
    local t = pool.find(c, a)
    if not t then return false, 'Unknown trailer.' end
    if name == 'takeOut' then ok, msg = takeOut(core, t, b == 'bulk')
    elseif name == 'park' then ok, msg = park(core, t)
    elseif name == 'hitch' then
      if t.place ~= 'out' then ok, msg = false, 'It is not out.'
      elseif (trailers.poolDistance(t.id) or 999) > trailers.NEAR_M then ok, msg = false, 'Back up to it first.'
      else ok, msg = trailers.hitchPool(t.id), 'Hitching your trailer…' end
    elseif name == 'fetch' then
      if t.place ~= 'left' then ok, msg = false, 'It is not out anywhere.'
      else
        local place = pool.homeFor(c, home)
        local g = M.spotPoint(c, place)
        if not place or not g then ok, msg = false, 'No free trailer spot to bring it to.'
        else
          local cost = pool.fetchCost(jobs.km(t.at.g[1], t.at.g[2], g[1], g[2]))
          if (c.money or 0) < cost then ok, msg = false, string.format('Not enough money (%d CZK needed).', cost)
          else
            economy.post(c, -cost, 'trailer', economy.nextId(c, 'trailer'), 'Delivery of ' .. t.name:lower())
            t.place, t.at = place, nil
            ok, msg = true, string.format('%s is brought %s for %d CZK.', t.name, place == 'home' and 'home' or 'to the headquarters', cost)
          end
        end
      end
    elseif name == 'service' then
      local factor, spot = serviceFactor(core, t)
      local broke = upkeep.normalize(t.breakdown)
      if not factor then ok, msg = false, 'Service it parked at home or the headquarters, or on your hitch at a fuel station.'
      else ok, msg = upkeep.service(c, t, nil, factor, spot) end
      if ok and broke and not t.breakdown then breakdownFixed(core, t, broke) end
    elseif name == 'roadside' then ok, msg = roadside(core, t)
    elseif name == 'repair' then ok, msg = repair(core, t)
    elseif name == 'sell' then ok, msg = pool.sell(c, t.id)
    end
  end
  return ok, msg
end

-- The phone's Trailers page.
function M.state(core)
  local S = core.state()
  local c = S.career
  pool.restore(c)
  local p = pose()
  local at = where(c, p)
  local rig = rigOf(core)
  local h, hq = pool.spots(c, home)
  local debt = (c.garage and c.garage.debt) or 0
  local out = { home = c.home ~= nil, homeSpots = h, hqSpots = hq, owned = #c.trailers.list, at = at, money = c.money or 0,
    busy = S.job ~= nil or nil, company = c.employment ~= nil or nil, list = {}, shop = {}, used = {},
    room = pool.homeFor(c, home) ~= nil, msg = S.trailerMsg }
  local onHitch = M.coupled(core)
  for _, t in ipairs(c.trailers.list) do
    local e = pool.entry(t)
    local row = { id = t.id, name = t.name, place = t.place, km = math.floor(t.km or 0), condition = t.condition,
      repair = t.repair or 0, value = pool.value(t), sellFor = pool.sellQuote(t), bulk = t.bulk, canBulk = e.bulk or nil,
      what = pool.FAMILIES[e.family].name, upkeep = upkeep.state(t, 1), hitched = onHitch and onHitch.id == t.id or nil,
      at = t.at and t.at.n or nil, needs = not canPull(rig, e) and needsText(e) or nil,
      loaded = t.load and (pool.loadOptions(e, t.load.cargo)[t.load.n] or {}).what or nil,
      carries = M.carriesText(e) }
    if t.place == 'left' and p and t.at then
      local km = jobs.km(p.lat, p.lon, t.at.g[1], t.at.g[2])
      row.km_away = math.floor(km * 10 + 0.5) / 10
      row.near = km * 1000 <= pool.NEAR_M or nil
      local g = M.spotPoint(c, pool.homeFor(c, home))
      row.fetch = g and pool.fetchCost(jobs.km(t.at.g[1], t.at.g[2], g[1], g[2])) or nil
    end
    row.canTake = (not S.job or (S.job.haul and S.job.haul.pool == t.id)) and not c.employment and not row.needs and (
      (t.place == 'home' and at == 'home') or (t.place == 'hq' and at == 'hq') or (t.place == 'left' and row.near)) or nil
    row.canPark = t.place == 'out' and at ~= nil or nil
    local factor = serviceFactor(core, t)
    row.canService = factor ~= nil and row.upkeep.due > 0 or nil
    row.serviceCost = factor and round5(row.upkeep.dueCost * factor) or nil
    row.repairCost = (t.place == 'home' or t.place == 'hq') and factor and round5((t.repair or 0) * factor) or nil
    -- on your hitch: repaired at a repair shop, home or the headquarters, like a car's body
    if not row.repairCost and row.hitched and (t.repair or 0) > 0 then
      local repairs = require('cargoEarth/repairs')
      row.repairCost = round5(t.repair * core.repairFactor(p))
      row.repairAway = not repairs.canHere('big', core.repairPlace()) and repairs.whereText('big') or nil
    end
    local broke = upkeep.normalize(t.breakdown)
    if broke then
      row.broken = broke.id == 'tyres' and 'Tyre flat' or 'Brake failed'
      row.roadsideCost = t.place == 'out' and (tonumber(broke.cost) or 0) or nil
    end
    out.list[#out.list + 1] = row
  end
  for _, e in ipairs(pool.CATALOGUE) do
    out.shop[#out.shop + 1] = { id = e.id, name = e.name, price = e.price, what = pool.FAMILIES[e.family].name,
      boxes = e.boxes, tankL = e.tankL, payload = e.payload, pulls = e.pulls, carries = M.carriesText(e),
      can = c.home ~= nil and out.room and debt <= 0 and (c.money or 0) >= e.price or nil }
  end
  local m = c.trailerMarket
  for _, l in ipairs(type(m) == 'table' and m.list or {}) do
    local e = pool.byId[l.cat]
    local km = p and l.seller and jobs.km(p.lat, p.lon, l.seller.g[1], l.seller.g[2]) or nil
    out.used[#out.used + 1] = { id = l.id, name = l.name, price = l.price, km = l.km, condition = l.condition,
      faults = l.faults, body = l.body, seller = l.seller and l.seller.n, away = km and math.floor(km * 10 + 0.5) / 10 or nil,
      what = pool.FAMILIES[e.family].name, minutesLeft = math.max(1, math.floor(l.left or 1)),
      can = c.home ~= nil and out.room and debt <= 0 and (c.money or 0) >= l.price or nil }
  end
  table.sort(out.used, function(a, b) return (a.away or 1e9) < (b.away or 1e9) end)
  return out
end

-- What a trailer carries, for the phone: "Boxes, coils, pipes, planks".
local LOAD_NAMES = { steel_coils = 'steel coils', steel_beams = 'steel pipes', lumber = 'planks', stone_blocks = 'marble',
  logs = 'logs', containers = 'containers', hay = 'hay bales', furniture = 'furniture' }
local LOAD_ORDER = { 'steel_coils', 'steel_beams', 'lumber', 'stone_blocks', 'logs', 'containers', 'hay', 'furniture' }
function M.carriesText(e)
  local out = {}
  local fam = pool.FAMILIES[e.family] or {}
  if (e.boxes or 0) > 0 then out[#out + 1] = string.format('%d cargo boxes', e.boxes) end
  if e.bulk then out[#out + 1] = 'dry bulk' end
  if e.tankL then out[#out + 1] = string.format('%d L tank', e.tankL) end
  if fam.chilled then out[#out + 1] = 'chilled food' end
  for _, id in ipairs(LOAD_ORDER) do
    if #pool.loadOptions(e, id) > 0 then out[#out + 1] = LOAD_NAMES[id] end
  end
  if fam.home then out[#out + 1] = 'home deliveries' end
  if e.tow then out[#out + 1] = 'tow jobs' end
  local text = table.concat(out, ', ')
  return text:sub(1, 1):upper() .. text:sub(2)
end

-- The trailer you pull for your own semi jobs: its catalogue entry and bulk mode, as cargoEarth/haul wants it.
function M.haulRig(core)
  local r = M.coupled(core)
  if not r then return nil end
  return { id = r.id, entry = r.entry, bulk = r.bulk }
end

-- What your trailers at home could do (for the board when nothing is on your hitch).
function M.parkedSummary(c)
  local out = {}
  for _, t in ipairs(pool.list(c)) do
    if t.place == 'home' or t.place == 'hq' or t.place == 'left' then out[#out + 1] = t.name end
  end
  return out
end

-- A stock load job at the pickup (unload false) or at the drop (true): the trailer is spawned again in its loaded (or
-- empty) stock config and the job goes on once it is back on the hitch. True when done. Uses core's freight load state
-- (S.freightLoad, marked load = true) so the delivery knows unloading has started.
M.SWAP_WAIT_S = 4
function M.loadWork(core, job, unload)
  local S = core.state()
  local t = pool.find(S.career, job.haul.pool)
  if not t then S.freightStatus = 'Your trailer for this load is gone.' return false end
  local state = S.freightLoad
  if not state or state.job ~= job or not state.load then
    state = { job = job, load = true }
    S.freightLoad = state
  end
  local command = unload and 'unload' or 'load'
  if state.command == command .. 'Done' or (not unload and state.command == 'unloadDone') then return true end
  local want = not unload and job.haul.amount or nil
  local done = (want == nil and t.load == nil) or (want ~= nil and t.load ~= nil and t.load.cargo == job.cargo and t.load.n == want)
  if done then
    if trailers.poolCoupled(t.id, playerId(core)) then
      state.command, S.freightStatus = command .. 'Done', nil
      return true
    end
    S.freightStatus = (trailers.hitching() or trailers.latching()) and (unload and 'Unloading…' or 'Loading…') or 'Couple your trailer.'
    return false
  end
  if state.command == command and S.clock < (state.sentAt or 0) + M.SWAP_WAIT_S then return false end
  -- the load comes on or off only with the trailer on your hitch here (no paid drop with the trailer left behind)
  if not trailers.poolCoupled(t.id, playerId(core)) then S.freightStatus = 'Couple your trailer.' return false end
  local ok, why = M.swapLoad(core, t, job.cargo, want)
  if why == 'wait' then S.freightStatus = unload and 'Unloading…' or 'Loading…' return false end
  state.command, state.sentAt = command, S.clock
  S.freightStatus = ok and (unload and 'Unloading…' or 'Loading…') or ('The load could not be put on: ' .. why)
  return false
end

-- A stock load job left (cancelled or failed): its load comes off the trailer.
function M.dropLoad(core, job)
  local t = job and job.haul and job.haul.pool and pool.find(core.state().career, job.haul.pool)
  if not (t and t.load) then return end
  -- on your hitch it is spawned again empty; standing elsewhere, it comes out empty the next time it is taken
  if t.place == 'out' and trailers.poolCoupled(t.id, playerId(core)) then
    local ok, why = M.swapLoad(core, t, nil, nil)
    if why == 'wait' then t.dropPending = true   -- taken off once its dents are kept (M.tick)
    elseif not ok then t.load = nil end
  else
    t.load = nil
  end
end

return M

-- Full vehicle snapshots travel through a private temporary file between the two Lua VMs.
local M = {}
local requests, capturing, serial = {}, {}, 0
local session, clock = tostring(os.time()), 0
M.DIR = '/settings/cargoEarth/vehicleState/'
M.LATE_S = 60   -- a request given up: its file may still come, and is removed this long after
local late, swept = {}, false   -- late: { path, at } of requests given up
-- What the car's damage was at its last snapshot, and when: { damage, at } per car table (gone with the car).
local seen = setmetatable({}, { __mode = 'k' })
-- An ordinary save takes a new snapshot only when the car was damaged since the last one, or this long after it
-- (wear the damage number does not show). Pausing, switching cars and parking always take one.
M.ROUTINE_S = 300
function M.complete(token, id, ok)
  local r = requests[token]
  if not r or r.id ~= id then return end
  requests[token] = nil
  local read, data = pcall(jsonReadFile, r.path)
  ok = ok and read and type(data) == 'table'
  if FS and FS.removeFile then FS:removeFile(r.path) end
  r.done(ok == true, data)
end

-- vid: another vehicle than the player's car (your own trailer, cargoEarth/rigs).
local function request(G, action, data, done, vid)
  if not G.vehicleState then return false end
  local target = vid or (G.playerId and G.playerId())
  if not target then return false end
  serial = serial + 1
  local path = M.DIR .. session .. '_' .. serial .. '.json'
  if FS and FS.directoryCreate then FS:directoryCreate(M.DIR) end
  if not swept then
    -- files left by an earlier game (a request given up while the game closed): never read again
    swept = true
    local okF, files = pcall(function() return FS and FS.findFiles and FS:findFiles(M.DIR, '*.json', 0, false, false) or {} end)
    for _, f in ipairs(okF and type(files) == 'table' and files or {}) do
      local name = type(f) == 'string' and f:match('([^/\\]+)$')
      if name and name:sub(1, #session + 1) ~= session .. '_' and FS.removeFile then pcall(FS.removeFile, FS, M.DIR .. name) end
    end
  end
  if data then
    local written, result = pcall(jsonWriteFile, path, data, false)
    if not written or result == false then return false end
  end
  requests[serial] = {id = target, path = path, done = done, at = clock}
  local ok, sent = pcall(G.vehicleState, action, path, serial, vid)
  if not ok or not sent then
    requests[serial] = nil
    if FS and FS.removeFile then FS:removeFile(path) end
    return false
  end
  return true
end

function M.tick(dt)
  clock = clock + math.max(0, dt or 0)
  for token, r in pairs(requests) do
    if clock - r.at > 10 then
      late[#late + 1] = { path = r.path, at = clock }   -- the vehicle may still write it
      M.complete(token, r.id, false)
    end
  end
  while late[1] and clock - late[1].at > M.LATE_S do
    if FS and FS.removeFile then pcall(FS.removeFile, FS, table.remove(late, 1).path) else table.remove(late, 1) end
  end
end

function M.capture(G, g, done)
  local car = g.car
  if not car then return false end
  if capturing[car] then
    table.insert(capturing[car], done)
    return true
  end
  -- the damage as the snapshot is asked for: a dent while the game writes it out leaves the next save due
  local revision, callbacks, before = car.damageRevision, {done}, G.damage and G.damage() or nil
  capturing[car] = callbacks
  local sent = request(G, 'capture', nil, function(ok, data)
    capturing[car] = nil
    ok = ok and type(data) == 'table' and data.format == 'v2' and car.damageRevision == revision
    if ok then
      car.physicalDamage = data
      -- a new snapshot of the car as it is: the mended parts' exclusions belonged to the old one (cargoEarth/repairs)
      car.restoreSkip, car.restoreFreshLua = nil, nil
      seen[car] = { damage = before, at = clock }
    end
    for _, callback in ipairs(callbacks) do callback(ok == true) end
  end)
  if not sent then capturing[car] = nil end
  return sent
end

-- Replacement must capture after any earlier save request finishes.
function M.captureFresh(G, g, done)
  local car = g.car
  if car and capturing[car] then
    table.insert(capturing[car], function()
      if g.car ~= car then done(false) return end
      if not M.capture(G, g, done) then done(false) end
    end)
    return true
  end
  return M.capture(G, g, done)
end

-- Does an ordinary save need a new snapshot of the car? (The snapshot is the slow part of a save: the whole car is
-- written out by the game, read back and kept in the career file.)
function M.due(G, g)
  local car = g.car
  local last = car and seen[car]
  if not last or not car.physicalDamage or clock - last.at >= M.ROUTINE_S then return true end
  local now = G.damage and G.damage() or nil
  if type(now) ~= 'number' or type(last.damage) ~= 'number' then return now ~= last.damage end
  return math.abs(now - last.damage) > 1
end

-- skip: { [part name] = true } parts the restore leaves as new (cargoEarth/repairs: a drivable repair, a spare tyre).
function M.restore(G, g, done, skip, freshLua)
  local data = g.car.physicalDamage
  if type(skip) == 'table' and next(skip) and type(data) == 'table' then
    local copy = {}
    for k, val in pairs(data) do copy[k] = val end
    copy.cargoEarthSkip = skip
    copy.cargoEarthFreshLua = freshLua and true or nil
    data = copy
  end
  return request(G, 'restore', data, done)
end

-- Your own trailer (cargoEarth/rigs): its dents are kept the same way, on its pool row (t.physicalDamage), so a
-- trailer taken out again, reset or towed keeps them until it is repaired.
function M.captureTrailer(G, vid, t, done)
  if capturing[t] then table.insert(capturing[t], done) return true end
  -- a repair while it is written out (clear bumps the revision) makes this snapshot old (Codex)
  local callbacks, revision = { done }, t.damageRevision
  capturing[t] = callbacks
  local sent = request(G, 'capture', nil, function(ok, data)
    capturing[t] = nil
    ok = ok and type(data) == 'table' and data.format == 'v2' and t.damageRevision == revision
    if ok then t.physicalDamage, t.restoreSkip = data, nil end
    for _, callback in ipairs(callbacks) do if callback then callback(ok == true) end end
  end, vid)
  if not sent then capturing[t] = nil end
  return sent
end

-- Before the trailer goes (parked, towed, a pause): a capture taken now. One already on its way may have been taken
-- before the latest knock, so this one waits for it and then takes another (Codex; like the car's fresh capture).
-- still(): false when, by then, the trailer is no longer in a shape to keep (mended in place, its dents going back on):
-- the capture just finished is the one that counts.
function M.captureTrailerFresh(G, vid, t, done, still)
  local waiting = capturing[t]
  if not waiting then return M.captureTrailer(G, vid, t, done) end
  table.insert(waiting, function(ok)
    if still and not still() then done(ok) return end
    if not M.captureTrailer(G, vid, t, done) then done(false) end
  end)
  return true
end

-- skipWords: parts whose name has one of these words stay as new (a new tyre on the trailer).
function M.restoreTrailer(G, vid, t, done, skipWords)
  local data = t.physicalDamage
  if type(data) ~= 'table' then return false end
  if type(skipWords) == 'table' and #skipWords > 0 then
    local copy = {}
    for k, val in pairs(data) do copy[k] = val end
    copy.cargoEarthSkipWords = skipWords
    data = copy
  end
  return request(G, 'restore', data, done or function() end, vid)
end

function M.clear(car)
  if car then
    -- (its file goes after the next save: persistence cleanup)
    car.physicalDamage, car.damageFile = nil, nil
    seen[car] = nil
    car.damageRevision = (car.damageRevision or 0) + 1
  end
end
return M

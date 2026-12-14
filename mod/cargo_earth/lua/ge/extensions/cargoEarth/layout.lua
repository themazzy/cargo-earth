-- Puts the phone (and the Menu app) into BeamNG.Earth's UI layout (".Earth", type beamngEarth) the first time Cargo Earth runs, just
-- above the speedometer (tacho2, bottom right), so new players do not have to find the UI Apps editor. Only that
-- layout, only when the phone is not in it, and only once: a player who moves or removes the phone afterwards keeps
-- their choice. Uses the game's own layout extension (ui_appLayouts), so the file is written the way the editor
-- writes it.
local M = {}

M.TYPE = 'beamngEarth'
M.FLAG = '/settings/cargoEarth/layout.json'
-- Each app is added once (its own flag): the phone just above the speedometer (tacho2 in Earth's layout: bottom 5px,
-- right 5px, 300 x 300), and the Menu app (the Menu window's host, a small corner box) top left.
M.APPS = {
  { name = 'cargoEarthPhone', flag = 'phoneAdded',
    placement = { position = 'absolute', bottom = '310px', right = '5px', width = '290px', height = '540px' } },
  { name = 'cargoEarthMenu', flag = 'menuAdded',
    placement = { position = 'absolute', top = '0px', left = '0px', width = '24px', height = '24px' } },
}

local function hasApp(layout, name)
  for _, app in ipairs(type(layout.apps) == 'table' and layout.apps or {}) do
    if type(app) == 'table' and type(app.appName) == 'string' and app.appName:lower() == name:lower() then return true end
  end
  return false
end

-- api: { layouts = function() -> list, addApp = function(filename, appName, placement) -> bool,
--        current = function() -> layout or nil, setCurrent = function(filename) }
-- flag: { read = function() -> table or nil, write = function(table) }
-- Returns 'added', 'present', 'done' (already handled once), 'none' (no Earth layout) or nil (no layout API).
function M.ensure(api, flag)
  if not api then return nil end
  local seen = flag.read()
  seen = type(seen) == 'table' and seen or {}
  local todo = {}
  for _, app in ipairs(M.APPS) do if not seen[app.flag] then todo[#todo + 1] = app end end
  if #todo == 0 then return 'done' end
  local ok, list = pcall(api.layouts)
  if not ok or type(list) ~= 'table' then return nil end
  local target
  for _, layout in ipairs(list) do
    if type(layout) == 'table' and layout.type == M.TYPE and type(layout.filename) == 'string' then
      -- the type's own file (beamngEarth.uilayout.json) before any copy the player made
      if not target or layout.filename:match('/' .. M.TYPE .. '%.uilayout%.json$') then target = layout end
    end
  end
  if not target then return 'none' end
  local result = 'present'
  for _, app in ipairs(todo) do
    if not hasApp(target, app.name) then
      local placement = {}
      for k, v in pairs(app.placement) do placement[k] = v end
      local okAdd, added = pcall(api.addApp, target.filename, app.name, placement)
      if not okAdd or added == false then return nil end     -- tried again next time
      result = 'added'
    end
  end
  if result == 'added' then
    -- the layout on screen is this one: show the apps now, not after a reload
    local okCur, cur = pcall(api.current)
    if okCur and type(cur) == 'table' and cur.filename == target.filename then pcall(api.setCurrent, target.filename) end
  end
  for _, app in ipairs(todo) do seen[app.flag] = true end
  seen.result, seen.layout = result, target.filename
  flag.write(seen)
  return result
end

-- Settings › Phone shape: the floating phone tall (portrait) or wide (landscape). The phone picks its layout from its
-- own box (wider than tall = landscape), so this only turns the phone's box in the UI layout on screen: width and
-- height swap, its anchor (right / bottom...) stays, so it grows from the same corner. A phone the player resized by
-- hand counts by its own shape.
local function px(v)
  if type(v) == 'number' then return v end
  return type(v) == 'string' and tonumber(v:match('^%s*([%d%.]+)%s*px%s*$')) or nil
end
local function shapeOf(placement)
  local w, h = px(placement and placement.width), px(placement and placement.height)
  if not w or not h then return nil end
  return w > h and 'land' or 'tall'
end
M.shapeOf = shapeOf

-- the layout on screen and its phone entries (0-based indexes, as applyPlacementPatch takes them)
local function phonesIn(api)
  if not api then return nil end
  local okC, cur = pcall(api.current)
  if not okC or type(cur) ~= 'table' or type(cur.filename) ~= 'string' then return nil end
  -- the file as it is now (the current layout can be an older copy)
  local layout = cur
  local okL, list = pcall(api.layouts)
  if okL and type(list) == 'table' then
    for _, l in ipairs(list) do
      if type(l) == 'table' and l.filename == cur.filename then layout = l break end
    end
  end
  local out = {}
  for i, app in ipairs(type(layout.apps) == 'table' and layout.apps or {}) do
    if type(app) == 'table' and type(app.appName) == 'string' and app.appName:lower() == 'cargoearthphone' then
      out[#out + 1] = { index = i - 1, placement = type(app.placement) == 'table' and app.placement or nil }
    end
  end
  return out, layout.filename
end

-- 'tall', 'land' or nil (no phone in the layout on screen, or a size not in pixels)
function M.phoneShape(api)
  local phones = phonesIn(api)
  return phones and phones[1] and shapeOf(phones[1].placement) or nil
end

-- shape = 'tall' | 'land'. Returns true (changed or already so) or false, why.
function M.setPhoneShape(api, shape)
  if shape ~= 'tall' and shape ~= 'land' then return false, 'Unknown shape.' end
  if not (api and api.patch) then return false, 'This game version cannot change it. Resize the phone in the UI Apps editor.' end
  local phones, filename = phonesIn(api)
  if not phones or #phones == 0 then return false, 'The phone is not in this UI layout.' end
  local changed = false
  for _, p in ipairs(phones) do
    local now = shapeOf(p.placement)
    if not now then return false, 'Resize the phone in the UI Apps editor.' end
    if now ~= shape then
      local placement = {}
      for k, v in pairs(p.placement) do placement[k] = v end
      placement.width, placement.height = p.placement.height, p.placement.width
      local ok, done = pcall(api.patch, filename, p.index, placement)
      if not ok or done == false then return false, 'Could not change the UI layout.' end
      changed = true
    end
  end
  -- show it now: the game reads the layout again and redraws its apps
  if changed then pcall(api.setCurrent, filename) end
  return true
end

-- The game's adapter.
function M.gameApi()
  local ext = rawget(_G, 'ui_appLayouts')
  if not ext and extensions and extensions.load then
    pcall(extensions.load, 'ui_appLayouts')
    ext = rawget(_G, 'ui_appLayouts')
  end
  if not (ext and ext.getAvailableLayouts and ext.addApp) then return nil end
  return {
    layouts = ext.getAvailableLayouts,
    addApp = ext.addApp,
    current = ext.getCurrentLayout or function() return nil end,
    setCurrent = ext.setCurrentLayout or function() end,
    patch = ext.applyPlacementPatch,
  }
end

function M.gameFlag()
  return {
    read = function() return jsonReadFile and jsonReadFile(M.FLAG) or nil end,
    write = function(t) if jsonWriteFile then jsonWriteFile(M.FLAG, t, true) end end,
  }
end

return M

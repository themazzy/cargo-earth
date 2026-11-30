-- cargoEarth/signmesh: the business signs as small render-only meshes. Each sign is its own COLLADA shape written to
-- the user folder's temp and shown by one TSStatic without collision. Letters and icons are flat rectangles from
-- cargoEarth/signglyphs, so a sign needs no textures and any real name in Latin, Greek or Cyrillic letters fits.
--
-- The mesh writing and the board shape follow the MIT-licensed "BeamNG.Earth Business Signs" add-on
-- (github.com/wyo-backroads/Beamngearth-Business-Signs, Copyright (c) 2026 wyo-backroads, TecnaGamer).
local M = {}

local FOLDER = '/temp/cargoEarthSigns/'
local GROUP = 'CargoEarthSigns'
local MATERIAL_FILE = '/art/cargoEarth/signs/main.materials.json'
local MATERIAL = 'cargoEarthSign_'
M.DEPTH = 0.045                 -- board thickness, m
local LIFT = 0.003              -- letters stand this far off the board
M.HEIGHT = 0.75                 -- board height, m
M.MAX_WIDTH = 7.5               -- widest board, m
M.MIN_WIDTH = 1.65
local LETTER_M = 0.55 / 26      -- metres per glyph pixel at full size (a 26 px line is 0.55 m)
local MAX_CHARS = 32

-- board colour and icon by what the place is
M.STYLES = {
  pizza = { 'brick', 'pizza' }, burger = { 'brick', 'burger' }, asian = { 'brick', 'bowl' }, kebab = { 'brick', 'kebab' },
  cafe = { 'brown', 'cup' }, czech = { 'wine', 'beer' }, pub = { 'wine', 'beer' }, restaurant = { 'brick', 'food' },
  grocery = { 'green', 'cart' }, shop = { 'green', 'cart' },
  fuel = { 'amber', 'fuel' }, electric = { 'teal', 'bolt' }, parts = { 'grey', 'wrench' }, garage = { 'grey', 'wrench' },
  warehouse = { 'blue', 'box' }, factory = { 'slate', 'factory' },
}
-- the words when the name can't be written with the sign's letters
M.LABELS = { restaurant = 'Restaurant', pizza = 'Pizza', burger = 'Burgers', asian = 'Restaurant', kebab = 'Kebab',
  cafe = 'Café', czech = 'Pub', pub = 'Pub', grocery = 'Grocery', shop = 'Shop', fuel = 'Fuel', electric = 'Charging',
  parts = 'Car parts', garage = 'Car repair', warehouse = 'Warehouse', factory = 'Works' }

local glyphFont
local function font()
  if not glyphFont then
    local raw = require('cargoEarth/signglyphs')
    glyphFont = { height = raw.height, baseline = raw.baseline, icon = raw.icon, glyphs = {}, icons = {}, raw = raw }
  end
  return glyphFont
end

local function parse(spec)
  local list, first = {}, true
  local advance = 0
  for word in spec:gmatch('%S+') do
    if first then advance, first = tonumber(word) or 0, false
    else
      local l, t, r, b = word:match('^([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)$')
      if l then list[#list + 1] = { tonumber(l), tonumber(t), tonumber(r), tonumber(b) } end
    end
  end
  return advance, list
end

local function glyph(code)
  local f = font()
  local g = f.glyphs[code]
  if g == nil then
    local spec = f.raw.glyphs[code]
    if spec then
      local advance, rects = parse(spec)
      g = { advance = advance, rects = rects }
    else g = false end
    f.glyphs[code] = g
  end
  return g or nil
end

local function icon(name)
  local f = font()
  local i = f.icons[name]
  if i == nil then
    local spec = f.raw.icons[name]
    i = false
    if spec then
      local _, rects = parse('0 ' .. spec)
      i = rects
    end
    f.icons[name] = i
  end
  return i or nil
end

-- UTF-8 code points of s (bad bytes become '?').
local function codes(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local c = s:byte(i)
    local code, len = 63, 1
    if c < 0x80 then code = c
    elseif c >= 0xC2 and c < 0xE0 and i + 1 <= n then code, len = (c % 0x20) * 64 + s:byte(i + 1) % 64, 2
    elseif c >= 0xE0 and c < 0xF0 and i + 2 <= n then
      code, len = ((c % 0x10) * 64 + s:byte(i + 1) % 64) * 64 + s:byte(i + 2) % 64, 3
    elseif c >= 0xF0 and i + 3 <= n then code, len = 0x10000, 4 end
    out[#out + 1] = code
    i = i + len
  end
  return out
end

local function clean(name)
  if type(name) ~= 'string' then return '' end
  return (name:gsub('%c', ' '):gsub('%s+', ' '):match('^%s*(.-)%s*$'))
end

-- The words on a sign: the place's name, or what it is when the font has too few of its letters (Chinese, Arabic...).
function M.text(name, style)
  local list = codes(clean(name))
  local known = 0
  for _, c in ipairs(list) do if glyph(c) then known = known + 1 end end
  if #list == 0 or known < #list * 0.8 then return M.LABELS[style] or M.LABELS.shop, true end
  return clean(name), false
end

-- The lettering of a sign: { width, height (glyph pixels), rects = { {l, t, r, b} } } with the icon first, then the
-- name; names longer than MAX_CHARS end in '…'.
function M.lettering(name, iconName)
  local f = font()
  local rects, x = {}, 0
  local pic = iconName and icon(iconName)
  if pic then
    local s = (f.height - 6) / f.icon        -- icon as tall as capitals and ascenders
    local top = 3
    for _, r in ipairs(pic) do rects[#rects + 1] = { r[1] * s, top + r[2] * s, r[3] * s, top + r[4] * s } end
    x = f.icon * s + 8
  end
  local list = codes(name or '')
  if #list > MAX_CHARS then
    local cut = MAX_CHARS - 1
    while cut > 1 and list[cut] == 32 do cut = cut - 1 end
    for i = #list, cut + 1, -1 do list[i] = nil end
    list[#list + 1] = 0x2026
  end
  local right = x
  for _, c in ipairs(list) do
    local g = glyph(c) or glyph(63)
    for _, r in ipairs(g.rects) do
      rects[#rects + 1] = { x + r[1], r[2], x + r[3], r[4] }
      if x + r[3] > right then right = x + r[3] end
    end
    x = x + g.advance
  end
  return { width = math.max(right, 1), height = f.height, rects = rects }
end

-- How wide a board this lettering wants, in metres.
function M.widthFor(lettering)
  return math.max(M.MIN_WIDTH, math.min(M.MAX_WIDTH, lettering.width * LETTER_M / 0.87 + 0.3))
end

------------------------------------------------------------------------------------------ mesh

local function point(sign, u, z, depth)
  return { sign.dx * u + sign.dy * depth + (sign.ox or 0), sign.dy * u - sign.dx * depth + (sign.oy or 0), z }
end

local function quad(mesh, material, a, b, c, d)
  local i = #mesh.positions
  for _, p in ipairs({ a, b, c, d }) do
    mesh.positions[#mesh.positions + 1] = string.format('%.4f %.4f %.4f', p[1], p[2], p[3])
  end
  local stream = mesh.triangles[material]
  if not stream then
    stream = {}
    mesh.triangles[material] = stream
    mesh.materials[#mesh.materials + 1] = material
  end
  -- COLLADA faces are counter-clockwise; the UVs index a shared four-vertex square.
  stream[#stream + 1] = string.format('%d 0 %d 1 %d 2 %d 0 %d 2 %d 3', i, i + 1, i + 2, i, i + 2, i + 3)
end

-- A box from u0..u1 along the sign, z0..z1 up, d0..d1 out from its back; every side but the back when open.
local function box(mesh, sign, material, u0, u1, z0, z1, d0, d1, open)
  local a, b, c, d = point(sign, u0, z0, d1), point(sign, u1, z0, d1), point(sign, u1, z1, d1), point(sign, u0, z1, d1)
  local e, f, g, j = point(sign, u0, z0, d0), point(sign, u1, z0, d0), point(sign, u1, z1, d0), point(sign, u0, z1, d0)
  quad(mesh, material, a, b, c, d)
  quad(mesh, material, e, f, b, a)
  quad(mesh, material, b, f, g, c)
  quad(mesh, material, d, c, g, j)
  quad(mesh, material, e, a, d, j)
  if not open then quad(mesh, material, f, e, j, g) end
end

-- The board's face: board box and letters on its front (the side facing out along (dy, -dx)).
local function face(mesh, sign, lettering, depth)
  local scale = math.min(sign.width * 0.87 / lettering.width, M.HEIGHT * 0.69 / lettering.height, LETTER_M)
  local cx, cy = lettering.width / 2, lettering.height / 2
  local z0 = sign.boardZ or 0
  for _, p in ipairs(lettering.rects) do
    local l, r = (p[1] - cx) * scale, (p[3] - cx) * scale
    local t, b = z0 + (cy - p[2]) * scale, z0 + (cy - p[4]) * scale
    quad(mesh, MATERIAL .. 'ink', point(sign, l, b, depth + LIFT), point(sign, r, b, depth + LIFT),
      point(sign, r, t, depth + LIFT), point(sign, l, t, depth + LIFT))
  end
end

-- The mesh of one sign. sign: { width, dx, dy, style, pole (height of the board's centre over the ground for a sign
-- on posts; nil on a wall) }, lettering from M.lettering. Coordinates are relative to the sign's own origin.
function M.build(sign, lettering)
  local mesh = { positions = {}, triangles = {}, materials = {} }
  local style = M.STYLES[sign.style] or M.STYLES.shop
  local color = MATERIAL .. style[1]
  local w, h = sign.width * 0.5, M.HEIGHT * 0.5
  if not sign.pole then
    box(mesh, sign, color, -w, w, -h, h, 0, M.DEPTH, true)
    face(mesh, sign, lettering, M.DEPTH)
    return mesh
  end
  -- on posts: a board with letters on both sides, its middle at the origin's depth
  local half = M.DEPTH / 2
  box(mesh, sign, color, -w, w, -h, h, -half, half)
  face(mesh, sign, lettering, half)
  local back = { width = sign.width, dx = -sign.dx, dy = -sign.dy }
  face(mesh, back, lettering, half)
  local post = MATERIAL .. 'post'
  for _, u in ipairs({ -w + 0.25, w - 0.25 }) do
    box(mesh, sign, post, u - 0.05, u + 0.05, -sign.pole, -h, -0.05, 0.05)
  end
  return mesh
end

local document = [[<?xml version="1.0" encoding="utf-8"?>
<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
<asset><created>2000-01-01T00:00:00Z</created><modified>2000-01-01T00:00:00Z</modified><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>
<library_effects>%s</library_effects>
<library_materials>%s</library_materials>
<library_geometries><geometry id="sign-geometry" name="CargoEarthSign"><mesh>
<source id="positions"><float_array id="position-data" count="%d">%s</float_array>
<technique_common><accessor source="#position-data" count="%d" stride="3"><param name="X" type="float"/><param name="Y" type="float"/><param name="Z" type="float"/></accessor></technique_common></source>
<source id="uvs"><float_array id="uv-data" count="8">0 0 1 0 1 1 0 1</float_array>
<technique_common><accessor source="#uv-data" count="4" stride="2"><param name="S" type="float"/><param name="T" type="float"/></accessor></technique_common></source>
<vertices id="vertices"><input semantic="POSITION" source="#positions"/></vertices>
%s
</mesh></geometry></library_geometries>
<library_visual_scenes><visual_scene id="scene"><node id="CargoEarthSign" name="CargoEarthSign"><instance_geometry url="#sign-geometry"><bind_material><technique_common>%s</technique_common></bind_material></instance_geometry></node></visual_scene></library_visual_scenes>
<scene><instance_visual_scene url="#scene"/></scene>
</COLLADA>
]]

function M.encode(mesh)
  local effects, materials, triangles, instances = {}, {}, {}, {}
  for i, name in ipairs(mesh.materials) do
    effects[i] = string.format('<effect id="%s-effect"><profile_COMMON><technique sid="common"><lambert><diffuse><color>0.45 0.45 0.45 1</color></diffuse></lambert></technique></profile_COMMON></effect>', name)
    materials[i] = string.format('<material id="%s" name="%s"><instance_effect url="#%s-effect"/></material>', name, name, name)
    local stream = mesh.triangles[name]
    triangles[i] = string.format('<triangles material="%s" count="%d"><input semantic="VERTEX" source="#vertices" offset="0"/><input semantic="TEXCOORD" source="#uvs" offset="1" set="0"/><p>%s</p></triangles>',
      name, #stream * 2, table.concat(stream, ' '))
    instances[i] = string.format('<instance_material symbol="%s" target="#%s"/>', name, name)
  end
  return string.format(document, table.concat(effects), table.concat(materials), #mesh.positions * 3,
    table.concat(mesh.positions, ' '), #mesh.positions, table.concat(triangles), table.concat(instances))
end

------------------------------------------------------------------------------------------ in the world

local shown = {}      -- key -> { obj, path }
local serial = 0
-- a new file name for every shape, also after a Lua reload: the game keeps shapes it loaded by their path
local stamp = tostring(os.time())

local function remove(path)
  if FS and FS:fileExists(path) then FS:removeFile(path) end
end

-- BeamNG keeps a compiled copy of every shape beside it and in temp/<lower-case path>.
local function removeShape(path)
  remove(path)
  local base = path:gsub('%.dae$', '')
  remove(base .. '.cdae')
  remove('/temp' .. base:lower() .. '.cdae')
end

local function group()
  local g = scenetree.findObject(GROUP)
  if g then return g end
  g = createObject('SimGroup')
  g.canSave = false
  g:registerObject(GROUP)
  scenetree.MissionGroup:addObject(g)
  return g
end

local function materials()
  if scenetree.findObject(MATERIAL .. 'ink') then return true end
  loadJsonMaterialsFile(MATERIAL_FILE)
  return scenetree.findObject(MATERIAL .. 'ink') ~= nil
end

function M.has(key) return shown[key] ~= nil end
function M.count()
  local n = 0
  for _ in pairs(shown) do n = n + 1 end
  return n
end
function M.keys()
  local list = {}
  for k in pairs(shown) do list[#list + 1] = k end
  return list
end

-- Put a sign in the world: sign { x, y, z (its origin), width, dx, dy, style, pole }. True, or false and why.
function M.show(key, sign, lettering)
  if shown[key] then return true end
  if not (scenetree and scenetree.MissionGroup and createObject and writeFile) then return false, 'no level' end
  if not materials() then return false, 'sign materials missing: ' .. MATERIAL_FILE end
  if not FS:directoryExists(FOLDER) then FS:directoryCreate(FOLDER, true) end
  serial = serial + 1
  local name = 'CargoEarthSign_' .. serial
  local path = FOLDER .. 'sign_' .. stamp .. '_' .. serial .. '.dae'
  removeShape(path)
  if writeFile(path, M.encode(M.build(sign, lettering))) == false then return false, 'could not write ' .. path end
  local obj = createObject('TSStatic')
  obj:setField('shapeName', 0, path)
  obj:setField('collisionType', 0, 'None')
  obj:setField('decalType', 0, 'None')
  obj:setField('dynamic', 0, 'true')
  obj.canSave = false
  obj:setPosition(vec3(sign.x, sign.y, sign.z))
  if obj:registerObject(name) == false then
    pcall(obj.delete, obj)
    removeShape(path)
    return false, 'could not add ' .. name
  end
  group():addObject(obj)
  shown[key] = { obj = obj, path = path }
  return true
end

function M.hide(key)
  local s = shown[key]
  if not s then return end
  shown[key] = nil
  pcall(s.obj.delete, s.obj)
  removeShape(s.path)
end

function M.clear()
  for key in pairs(shown) do M.hide(key) end
  local g = scenetree and scenetree.findObject and scenetree.findObject(GROUP)
  if g then pcall(g.delete, g) end
  shown = {}
end

-- After a level change the objects are gone with the level: forget them and the files they used.
function M.forget()
  for _, s in pairs(shown) do removeShape(s.path) end
  shown = {}
end

-- Leftovers of an earlier game or Lua reload: its signs in the level and their shape files.
function M.sweep()
  local g = scenetree and scenetree.findObject and scenetree.findObject(GROUP)
  if g then pcall(g.delete, g) end
  if not (FS and FS.findFiles and FS:directoryExists(FOLDER)) then return end
  for _, f in ipairs(FS:findFiles(FOLDER, '*', 0, false, false) or {}) do remove(f) end
end

return M

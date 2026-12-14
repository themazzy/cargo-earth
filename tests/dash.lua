local dash = require('cargoEarth/dash')
dash.setReady(true)
local total = 0
local function test(name, fn)
  local ok, why = pcall(fn)
  assert(ok, name .. ': ' .. tostring(why))
  total = total + 1
  print('PASS ' .. name)
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end

-- a store that keeps the settings in memory
local saved
dash.store = { read = function() return saved end, write = function(t) saved = t end }
local function reset(t) saved = t dash.load() end

-- A small car like the Pigeon (right-hand drive: the driver sits at -x): a dashboard of nodes across the car, a
-- windscreen above it, the steering column in front of the driver, and the driver camera.
local EYE = { x = -0.316, y = 0.1, z = 1.25 }
local function car(eye)
  local nodes = {}
  local function n(name, x, y, z, group) nodes[#nodes + 1] = { name = name, pos = { x = x, y = y, z = z }, groups = { group } } end
  for i = -3, 3 do
    n('dsh2_' .. i, i * 0.2, -0.457, 0.87, 'pigeon_dash')
    n('dsh1_' .. i, i * 0.2, -0.457, 0.99, 'pigeon_dash')
    n('ws_' .. i, i * 0.2, -0.75, 1.32, 'pigeon_body')
  end
  n('steer1', eye.x, -0.25, 1.0, 'pigeon_steer')
  n('steer2', eye.x, -0.3, 0.9, 'pigeon_steer')
  n('floor', 0, -0.4, 0.3, 'pigeon_body')
  return nodes
end

test('a car\'s phone is forgotten when it is respawned', function()
  dash.partCar(7)
  assert(dash.isPartCar(7) and not dash.isPartCar(8))
  dash.dropCar(7)
  assert(not dash.isPartCar(7), 'a respawn without the part forgets it')
  dash.partCar(3)
  dash.forget()
  assert(not dash.isPartCar(3))
end)

test('the driver\'s head comes from the car\'s driver camera', function()
  local vdata = { nodes = { [0] = { name = 'a', pos = { x = 0, y = 0, z = 0 } }, [5] = { pos = { x = -0.3, y = 0.1, z = 1.2 } } },
    cameras = { onboard = { { name = 'driver', camNodeID = 5, x = 9, y = 9, z = 9 } } } }
  local eye, node = dash.eyeOf(vdata)
  assert(eye and near(eye.x, -0.3) and near(eye.z, 1.2) and node == 5, 'the camera\'s own node, where the game put it')
  vdata.cameras = { occupant = { FL = { x = 0.3, y = 0.1, z = 1.2, defaultPermissionMode = 'passenger' },
    FR = { x = -0.31, y = 0.12, z = 1.21, defaultPermissionMode = 'driver' } },
    onboard = { { name = 'hood', x = 0, y = -0.55, z = 1.18 } } }
  eye = dash.eyeOf(vdata)
  assert(near(eye.x, -0.31), 'the driver\'s seat, not a passenger\'s')
  vdata.cameras = { onboard = { { name = 'hood', x = 0, y = -0.55, z = 1.18 } } }
  assert(dash.eyeOf(vdata) == nil, 'never the hood camera')
  assert(dash.eyeOf({ nodes = {} }) == nil and dash.eyeOf(nil) == nil)
  local list = dash.nodesOf({ nodes = { [0] = { name = 'a', pos = { x = 1, y = 2, z = 3 }, group = { [0] = 'g' } },
    [1] = { name = 'cam', pos = { x = 0, y = 0, z = 0 } }, [2] = { pos = { x = 0, y = 0, z = 0 } } } }, 1)
  assert(#list == 1 and list[1].name == 'a' and list[1].groups[1] == 'g', 'named nodes only, not the camera\'s')
end)

test('the phone stands on the dash, toward the middle, below the eyes, facing the driver', function()
  local spot = assert(dash.findSpot(car(EYE), EYE))
  assert(spot.group == 'pigeon_dash', 'it hangs on the dash, not the steering column or the windscreen: ' .. spot.group)
  assert(near(spot.centre.y, -0.43, 1e-6) and near(spot.centre.z, 1.07, 1e-6), 'on top of the dash, at its back edge')
  assert(spot.centre.x > EYE.x and spot.centre.x < 0, 'between the driver and the middle of the car')
  assert(spot.ref.name ~= spot.x.name and spot.ref.name ~= spot.y.name and spot.x.name ~= spot.y.name)
  local _, yaw = dash.placement(spot)
  assert(yaw > 0 and yaw % dash.YAW_STEP == 0, 'turned toward a driver on the right, in mesh steps: ' .. yaw)
  -- left-hand drive: the same car mirrored
  local lhd = { x = 0.316, y = 0.1, z = 1.25 }
  local spot2 = assert(dash.findSpot(car(lhd), lhd))
  local _, yaw2 = dash.placement(spot2)
  assert(yaw2 == -yaw and spot2.centre.x > 0, 'mirrored for a driver on the left')
  -- a tall truck: the phone never sits above the driver's line of sight
  local truck = { x = -0.5, y = 0.3, z = 1.12 }
  local spot3 = assert(dash.findSpot(car(truck), truck))
  assert(spot3.centre.z <= truck.z - 0.12 + 1e-9)
  local none, why = dash.findSpot({}, EYE)
  assert(none == nil and why, 'no dash, no phone')
  assert(dash.findSpot(car(EYE), nil) == nil, 'no driver camera, no phone')
end)

test('behind the wheel: straight ahead of the driver, kept apart from the middle spot', function()
  reset(nil)
  assert(dash.where() == 'middle', 'the middle of the dash by default')
  local mid = assert(dash.findSpot(car(EYE), EYE))
  local spot = assert(dash.findSpot(car(EYE), EYE, 'wheel'))
  assert(spot.where == 'wheel' and mid.where == 'middle')
  assert(near(spot.centre.x, EYE.x), 'in line with the driver\'s head: ' .. spot.centre.x)
  assert(spot.group == 'pigeon_dash', 'on the dash, not the steering column: ' .. spot.group)
  assert(spot.centre.z <= EYE.z - 0.12 + 1e-9 and spot.centre.z > 1.0, 'above the wheel rim, below the eyes')
  local _, yaw = dash.placement(spot)
  assert(yaw == 0, 'faces the driver straight on: ' .. yaw)
  local lhd = { x = 0.316, y = 0.1, z = 1.25 }
  assert(near(assert(dash.findSpot(car(lhd), lhd, 'wheel')).centre.x, lhd.x), 'left-hand drive too')
  -- a car measured for the middle is measured again behind the wheel, and its nudges are kept per place
  dash.setOn(true)
  dash.setSpot('pigeon', mid)
  dash.nudge('pigeon', 'z', 1)
  assert(dash.setWhere('wheel') and not dash.setWhere('wheel') and not dash.setWhere('roof'))
  assert(dash.spot('pigeon') == nil and dash.state({ model = 'pigeon' }).placed == false, 'measured again for the wheel')
  assert(dash.nudgeOf('pigeon').z == 0, 'the middle\'s nudge does not move the wheel phone')
  dash.setSpot('pigeon', spot)
  assert(dash.partFor('pigeon') and dash.state({ model = 'pigeon' }).where == 'wheel')
  dash.load()
  assert(dash.where() == 'wheel' and dash.spot('pigeon').where == 'wheel', 'kept through a restart')
  dash.setWhere('middle')
  assert(dash.spot('pigeon') and dash.spot('pigeon').where == 'middle', 'the middle spot was not overwritten')
  assert(near(dash.nudgeOf('pigeon').z, 0.01) and dash.partFor('pigeon'), 'back in the middle, as it was')
  reset(nil)
end)

test('the part covers the screen with a 6 x 12 click grid and moves with the nudges', function()
  local spot = assert(dash.findSpot(car(EYE), EYE))
  local part = dash.buildPart(spot)
  assert(part.slotType == dash.SLOT and part.partName == dash.PART and part.information.value == 0)
  local n = 1 + dash.COLS * dash.ROWS + #dash.BUTTONS
  assert(#part.triggers2 == n and #part.triggerEventLinks2 == n)
  local centre, yaw = dash.placement(spot)
  assert(part.flexbodies[2][1] == 'cargo_earth_phone_body' .. dash.meshSuffix(yaw))
  assert(part.flexbodies[3][1] == 'cargo_earth_phone_screen' .. dash.meshSuffix(yaw))
  assert(part.flexbodies[2][2][1] == spot.group and near(part.flexbodies[2][4].pos.z, centre.z, 1e-4))
  local first, last = part.triggers2[2], part.triggers2[1 + dash.COLS * dash.ROWS]
  -- the game reads every part's rows in the first part's header order, so the header is the stock cars' one, in order
  local stock = { 'id', 'idRef:', 'idX:', 'idY:', 'type', 'size', 'baseRotation', 'rotation', 'translation', 'baseTranslation' }
  for i, h in ipairs(stock) do assert(part.triggers2[1][i] == h, 'header column ' .. i) end
  assert(#part.triggers2[1] == #stock and #first == #stock + 1 and first[5] == 'box' and type(first[#first].baseTranslationGlobal) == 'table')
  assert(first[1] == 'cep_1_1' and first[2] == spot.ref.name and first[3] == spot.x.name and first[4] == spot.y.name)
  local a, b = first[11].baseTranslationGlobal, last[11].baseTranslationGlobal
  assert(a.z > b.z and near(a.z - b.z, dash.SCREEN_H * (dash.ROWS - 1) / dash.ROWS, 1e-3), 'top row above the bottom row')
  assert(near((a.x + b.x) / 2, centre.x, 3e-3) and near((a.z + b.z) / 2, centre.z, 1e-3), 'the grid is centred on the screen')
  local size = first[6]
  assert(size.x > 0 and size.y > 0 and size.z > 0)
  assert(part.triggerEventLinks2[2][3] == 'cargoEarthTap_1_1')
  -- the grid lies just behind the screen glass, inside the case, thin and clear, the whole cell with no gaps
  local face = { x = -math.sin(math.rad(yaw)), y = math.cos(math.rad(yaw)), z = 0 } -- the screen faces the driver
  local depth = dash.vec.dot(dash.vec.sub(a, centre), face)
  assert(depth < 0 and depth - size.y / 2 > -0.0125 and depth + size.y / 2 < -0.0004, 'behind the screen: ' .. depth)
  assert(near(size.x, dash.SCREEN_W / dash.COLS, 1e-9) and near(size.z, dash.SCREEN_H / dash.ROWS, 1e-9) and size.y <= 0.004)
  assert(first[11].color[4] <= 0.05, 'nearly clear')
  -- the six buttons stand beside the screen, left and right of it; the phone page decides what they do
  local accept, up, work, menu
  for i = n - #dash.BUTTONS + 1, n do
    local row = part.triggers2[i]
    if row[1] == 'ceb_l1' then accept = row end
    if row[1] == 'ceb_r1' then up = row end
    if row[1] == 'ceb_b1' then work = row end
    if row[1] == 'ceb_b4' then menu = row end
    assert(row[11].label == '', 'the car sets the label to what the button does now')
  end
  assert(accept and up and part.triggerEventLinks2[n][3] == dash.buttonAction(dash.BUTTONS[#dash.BUTTONS].id))
  assert(part.triggerEventLinks2[n][3] == 'cargoEarthButton_b4' and dash.isButton('l1') and dash.isButton('b1') and not dash.isButton('up'))
  assert(accept[6].y == dash.DEPTH, 'the buttons keep their depth')
  local pa, pu = accept[11].baseTranslationGlobal, up[11].baseTranslationGlobal
  local function side(p) return dash.vec.dot(dash.vec.sub(p, centre), { x = math.cos(math.rad(yaw)), y = math.sin(math.rad(yaw)), z = 0 }) end
  assert(side(pa) > dash.SCREEN_W / 2 and side(pu) < -dash.SCREEN_W / 2, 'left and right of the screen')
  -- the tab row below the screen: Work on the left, Menu on the right, under the screen and the side buttons
  local pw, pm = work[11].baseTranslationGlobal, menu[11].baseTranslationGlobal
  assert(pw.z < centre.z - dash.SCREEN_H / 2 - dash.BOTTOM_H / 2 and near(pw.z, pm.z, 1e-4), 'below the screen')
  assert(side(pw) > 0 and side(pm) < 0 and near(side(pw), -side(pm), 1e-4), 'left to right, centred')
  assert(near(side(pw) + dash.BOTTOM_W / 2, side(pa) + dash.BUTTON_W / 2, 1e-4), 'as wide as the side buttons reach')
  assert(near(work[6].x, dash.BOTTOM_W, 1e-9) and near(work[6].z, dash.BOTTOM_H, 1e-9))
  -- nudged 3 cm up: everything moves with it
  local up = dash.buildPart(spot, { x = 0, y = 0, z = 0.03 })
  assert(near(up.flexbodies[2][4].pos.z, part.flexbodies[2][4].pos.z + 0.03, 1e-4))
  assert(near(up.triggers2[2][11].baseTranslationGlobal.z, a.z + 0.03, 1e-4))
  assert(dash.meshSuffix(30) == '_yp30' and dash.meshSuffix(-5) == '_ym5' and dash.meshSuffix(0) == '_yp0')
end)

test('a landscape phone: the wide meshes, a 12 x 6 grid over the wide screen, buttons beside it, a wide page', function()
  local spot = assert(dash.findSpot(car(EYE), EYE))
  local part = dash.buildPart(spot, nil, nil, 'land')
  local d = dash.dims('land')
  assert(d.cols == 12 and d.rows == 6 and near(d.w, dash.SCREEN_H) and near(d.h, dash.SCREEN_W))
  local n = 1 + d.cols * d.rows + #dash.BUTTONS
  assert(#part.triggers2 == n and #part.triggerEventLinks2 == n)
  local centre, yaw = dash.placement(spot)
  assert(part.flexbodies[2][1] == 'cargo_earth_phone_land_body' .. dash.meshSuffix(yaw))
  assert(part.flexbodies[3][1] == 'cargo_earth_phone_land_screen' .. dash.meshSuffix(yaw))
  local ctl = part.controller[2][2]
  assert(ctl.cols == 12 and ctl.rows == 6 and ctl.width == 1120 and ctl.height == 580 and ctl.shape == 'land')
  local first, last = part.triggers2[2], part.triggers2[1 + d.cols * d.rows]
  assert(first[1] == 'cep_1_1' and last[1] == 'cep_12_6' and part.triggerEventLinks2[1 + d.cols * d.rows][3] == 'cargoEarthTap_12_6')
  local a, b = first[11].baseTranslationGlobal, last[11].baseTranslationGlobal
  assert(near(a.z - b.z, d.h * (d.rows - 1) / d.rows, 1e-3), 'rows span the short height')
  local across = { x = math.cos(math.rad(yaw)), y = math.sin(math.rad(yaw)), z = 0 }
  local function side(p) return dash.vec.dot(dash.vec.sub(p, centre), across) end
  assert(near(side(a) - side(b), d.w * (d.cols - 1) / d.cols, 1e-3), 'columns span the wide screen')
  assert(near(first[6].x, d.w / d.cols, 1e-9) and near(first[6].z, d.h / d.rows, 1e-9))
  -- three side buttons fit beside the 10 cm high phone (rim included), the tab row spans its width
  local rows = {}
  for i = n - #dash.BUTTONS + 1, n do rows[part.triggers2[i][1]] = part.triggers2[i] end
  local top, bottom = rows.ceb_l1[11].baseTranslationGlobal, rows.ceb_l3[11].baseTranslationGlobal
  local bh = rows.ceb_l1[6].z
  assert(bh < dash.BUTTON_H and top.z + bh / 2 <= centre.z + d.h / 2 + dash.RIM + 1e-6, 'top button within the phone')
  assert(bottom.z - bh / 2 >= centre.z - d.h / 2 - dash.RIM - 1e-6, 'bottom button within the phone')
  assert(side(rows.ceb_l1[11].baseTranslationGlobal) > d.w / 2 and side(rows.ceb_r1[11].baseTranslationGlobal) < -d.w / 2)
  local w4 = rows.ceb_b4[11].baseTranslationGlobal
  assert(w4.z < centre.z - d.h / 2 and side(w4) < -d.w / 2 + 0.05, 'tab row under the wide phone')
  -- the portrait part is as before
  local tall = dash.buildPart(spot, nil, nil, 'tall')
  assert(tall.flexbodies[2][1] == 'cargo_earth_phone_body' .. dash.meshSuffix(yaw) and tall.controller[2][2].width == 580)
  assert(#tall.triggers2 == 1 + 72 + #dash.BUTTONS and tall.controller[2][2].shape == 'tall')
end)

test('Settings: the dash phone shape is kept, and the part follows it', function()
  reset(nil)
  local spot = assert(dash.findSpot(car(EYE), EYE))
  dash.setOn(true)
  dash.setSpot('pigeon', spot)
  assert(dash.shape() == 'tall' and dash.partFor('pigeon').controller[2][2].shape == 'tall')
  assert(dash.setShape('land') and not dash.setShape('land') and not dash.setShape('round'))
  assert(dash.partFor('pigeon').controller[2][2].shape == 'land' and dash.state({ model = 'pigeon' }).shape == 'land')
  dash.load()
  assert(dash.shape() == 'land', 'kept through a restart')
  dash.setShape('tall')
  reset(nil)
end)

test('the click boxes lie flat on the turned phone, as the game turns a box trigger', function()
  local spot = assert(dash.findSpot(car(EYE), EYE))
  local v = dash.vec
  for _, yaw in ipairs({ 0, 15, -35, 70 }) do
    local rot, err = dash.boxTurn(spot, yaw)
    assert(err < 1e-6, 'exact at yaw ' .. yaw .. ': ' .. err)
    local bx, by, bz = dash.boxAxes(spot, { x = math.rad(rot.x), y = math.rad(rot.y), z = math.rad(rot.z) })
    local across = dash.turn({ x = 1, y = 0, z = 0 }, yaw)
    local out = dash.turn({ x = 0, y = 1, z = 0 }, yaw)
    assert(near(v.dot(bx, across), 1, 1e-5) and near(bz.z, 1, 1e-5) and near(math.abs(v.dot(by, out)), 1, 1e-5))
  end
  -- a slanted frame (nodes not square to the car) still gives flat boxes
  local skew = { ref = { name = 'a', pos = { x = 0, y = -0.5, z = 0.9 } }, x = { name = 'b', pos = { x = 0.5, y = -0.42, z = 0.95 } },
    y = { name = 'c', pos = { x = 0.1, y = -0.7, z = 1.1 } } }
  local _, err = dash.boxTurn(skew, 25)
  assert(err < 1e-6, 'slanted frame: ' .. err)
  -- without a turn the game lays the box with its y through the frame (the reason a turn is needed at all)
  local _, by = dash.boxAxes(spot, { x = 0, y = 0, z = 0 })
  assert(by and math.abs(by.z) < 1.000001)
  local part = dash.buildPart(spot)
  local row = part.triggers2[2]
  assert(row[7].x == dash.boxTurn(spot, select(2, dash.placement(spot))).x, 'the grid rows carry the turn')
  assert(near(row[6].x, dash.SCREEN_W / dash.COLS) and near(row[6].y, dash.GRID_DEPTH), 'boxes the size of a cell')
end)

test('Settings: the switch, the measured spots and the nudges are kept, per car model', function()
  reset(nil)
  assert(not dash.isOn() and dash.partFor('pigeon') == nil)
  local spot = assert(dash.findSpot(car(EYE), EYE))
  dash.setOn(true)
  assert(dash.partFor('pigeon') == nil, 'not measured yet')
  dash.setSpot('pigeon', spot)
  assert(dash.partFor('pigeon') and dash.partFor('covet') == nil)
  assert(dash.nudge('pigeon', 'z', 1) and dash.nudge('pigeon', 'z', 1) and dash.nudge('pigeon', 'y', -1))
  assert(near(dash.nudgeOf('pigeon').z, 0.02) and near(dash.nudgeOf('pigeon').y, -0.01) and dash.nudgeOf('covet').z == 0)
  assert(not dash.nudge('pigeon', 'w', 1), 'only x, y and z')
  for _ = 1, 40 do dash.nudge('pigeon', 'x', 1) end
  assert(near(dash.nudgeOf('pigeon').x, dash.NUDGE_MAX) and not dash.nudge('pigeon', 'x', 1), 'it stops at the limit')
  -- read back from the file
  dash.load()
  assert(dash.isOn() and dash.spot('pigeon') and near(dash.spot('pigeon').centre.z, spot.centre.z))
  assert(near(dash.nudgeOf('pigeon').z, 0.02))
  local st = dash.state({ id = 4, model = 'pigeon', config = { partsTree = { children = {} } } })
  assert(st.on and st.car and st.placed and not st.fitted and st.nudged and st.nudge.z == 2)
  assert(dash.nudge('pigeon', 'reset') and not dash.state({ id = 4, model = 'pigeon' }).nudged)
  -- a spot measured by an older way of measuring is measured again
  saved.spots.pigeon.v = dash.SPOT_VERSION - 1
  dash.load()
  assert(dash.spot('pigeon') == nil)
  assert(dash.state(nil).car == false)
end)

test('the parts tree chooses the phone, or not', function()
  local tree = { chosenPartName = 'pigeon', children = { pigeon_mod = { chosenPartName = '' } } }
  assert(not dash.treeHasPhone(tree))
  assert(dash.setTreePhone(tree, true) and dash.treeHasPhone(tree) and tree.children.pigeon_mod)
  assert(tree.children[dash.SLOT].partPath == '/' .. dash.SLOT .. '/' .. dash.PART)
  dash.setTreePhone(tree, false)
  assert(not dash.treeHasPhone(tree) and tree.children[dash.SLOT] == nil)
  assert(not dash.setTreePhone(nil, true))
end)

test('the game\'s part lookup gets the slot and the part, only while the switch is on and the car is measured', function()
  reset(nil)
  local main = { partName = 'pigeon', slotType = 'main', slots2 = { { name = 'pigeon_mod', allowTypes = { 'pigeon_mod' } } } }
  local function copy(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == 'table' and copy(v) or v end return o end
  local io = {
    getPart = function(_, name) if name == 'pigeon' then return copy(main), 'pigeon.jbeam' end end,
    getAvailableParts = function() return { pigeon = { description = 'Pigeon' } } end,
    getAvailableSlotNameMap = function() return { main = { 'pigeon' } } end,
    getCompatiblePartNamesForSlot = function() return { 'other' }, {} end,
  }
  local orig = io.getPart
  local ctx = { preloadedDirs = { '/vehicles/pigeon/', '/vehicles/common/' } }
  assert(dash.modelOf(ctx) == 'pigeon')
  assert(dash.install(io) and dash.install(io), 'installs once')
  local function slots() return #io.getPart(ctx, 'pigeon').slots2 end
  assert(slots() == 1 and io.getPart(ctx, dash.PART) == nil, 'off: the car is untouched')
  dash.setOn(true)
  assert(slots() == 1, 'on, but this model is not measured yet')
  dash.setSpot('pigeon', assert(dash.findSpot(car(EYE), EYE)))
  local p = io.getPart(ctx, 'pigeon')
  assert(#p.slots2 == 2 and p.slots2[2].name == dash.SLOT and p.slots2[2].default == '', 'an empty slot: traffic stays without')
  assert(#main.slots2 == 1, 'the game\'s cached part is not changed')
  local part = io.getPart(ctx, dash.PART)
  assert(part and part.slotType == dash.SLOT)
  local names = io.getCompatiblePartNamesForSlot(ctx, p.slots2[2])
  assert(#names == 1 and names[1] == dash.PART)
  assert(io.getCompatiblePartNamesForSlot(ctx, p.slots2[1])[1] == 'other')
  assert(io.getAvailableParts(ctx)[dash.PART] and io.getAvailableSlotNameMap(ctx)[dash.SLOT][1] == dash.PART)
  assert(io.getPart({ preloadedDirs = { '/vehicles/covet/' } }, dash.PART) == nil, 'another model has its own spot')
  dash.uninstall()
  assert(io.getPart == orig, 'the game\'s own functions are put back')
  dash.setOn(false)
end)

test('unloading leaves later add-on wrappers installed and old Cargo wrappers become passive', function()
  reset(nil)
  dash.setOn(true)
  dash.setSpot('pigeon', assert(dash.findSpot(car(EYE), EYE)))
  local ctx = {preloadedDirs = {'/vehicles/pigeon/'}}
  for _, radioFirst in ipairs({false, true}) do
    local io = {
      getPart = function(_, name) if name == 'pigeon' then return {slotType = 'main', slots2 = {}} end end,
      getAvailableParts = function() return {} end,
      getAvailableSlotNameMap = function() return {} end,
      getCompatiblePartNamesForSlot = function() return {'base'}, {} end,
    }
    local radio = {}
    local function installRadio()
      for name, f in pairs(io) do
        local original = f
        radio[name] = function(...) return original(...) end
        io[name] = radio[name]
      end
    end
    if radioFirst then installRadio() end
    assert(dash.install(io))
    if not radioFirst then installRadio() end
    local top = io.getPart
    assert(dash.install(io) and io.getPart == top, 'install is idempotent under a later wrapper')
    assert(#io.getPart(ctx, 'pigeon').slots2 == 1)
    dash.uninstall()
    for name, wrapper in pairs(radio) do assert(io[name] == wrapper, name .. ' keeps EarthRadio installed') end
    assert(#io.getPart(ctx, 'pigeon').slots2 == 0, 'retained Cargo hook no longer injects slots')
    assert(io.getPart(ctx, dash.PART) == nil and io.getAvailableParts(ctx)[dash.PART] == nil)
    assert(io.getAvailableSlotNameMap(ctx)[dash.SLOT] == nil)
    assert(io.getCompatiblePartNamesForSlot(ctx, {name = dash.SLOT})[1] == 'base')
    assert(dash.install(io), 'Cargo can reload on top of the retained chain')
    assert(#io.getPart(ctx, 'pigeon').slots2 == 1, 'reinstall injects the phone once')
    dash.uninstall()
    assert(io.getPart == radio.getPart and #io.getPart(ctx, 'pigeon').slots2 == 0)
  end
  dash.setOn(false)
end)

test('a loaded car keeps only first groups; the car as it loaded keeps them all', function()
  -- after loading, the game deletes node.group and leaves node.firstGroup (a number from vdata.groups)
  local vdata = { groups = { ferax_dash = 3, ferax_body = 0 },
    nodes = { [0] = { name = 'dsh', cid = 0, pos = { x = 0, y = -0.55, z = 0.72 }, firstGroup = 3 },
      [1] = { name = 'cam', cid = 1, pos = { x = 0.3, y = 0.2, z = 1.1 } } } }
  local list = dash.nodesOf(vdata, 1)
  assert(#list == 1 and list[1].groups[1] == 'ferax_dash', 'first group read back by number')
  reset({ on = false })
  dash.captureLoading(7, { model = 'ferax', nodes = { dsh = { name = 'dsh', pos = { x = 0, y = 0, z = 0 }, group = { [0] = 'b', [3] = 'a' } } } })
  assert(dash.loadedNodes(7) == nil, 'nothing kept while the switch is off')
  reset({ on = true })
  dash.captureLoading(7, { model = 'ferax', nodes = { dsh = { name = 'dsh', pos = { x = 0, y = 0, z = 0 }, group = { [0] = 'b', [3] = 'a' } },
    cam = { name = 'cam', pos = { x = 1, y = 0, z = 0 } } } })
  local l = dash.loadedNodes(7, 'ferax', 'cam')
  assert(#l == 1 and l[1].groups[1] == 'a' and l[1].groups[2] == 'b', 'all groups kept, camera node left out')
  assert(dash.loadedNodes(7, 'pigeon') == nil, 'another model is not mixed up')
  reset({ on = false })
  dash.captureLoading(7, { model = 'ferax', nodes = {} })
  reset({ on = true })
  assert(dash.loadedNodes(7) == nil, 'a reload while the switch is off forgets the old nodes')
  for i = 1, dash.KEEP_LOADED do dash.captureLoading(100 + i, { model = 'x', nodes = { a = { name = 'a', pos = { x = 0, y = 0, z = 0 } } } }) end
  assert(dash.loadedNodes(7) == nil, 'only the last few cars are kept')
  dash.forgetLoaded()
end)

print('Dash phone: ' .. total .. ' checks passed')

test('the boxes found off the screen in the car are measured and moved onto it, per model', function()
  reset(nil)
  local live = require('cargoEarth/dashlive')
  local v = dash.vec
  local spot = assert(dash.findSpot(car(EYE), EYE))
  dash.setOn(true)
  dash.setSpot('pigeon', spot)
  local centre, yaw = dash.placement(spot)
  -- the car stands somewhere in the world, turned 30 degrees; the game put the boxes 2 cm to one side
  local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
  local function world(p) return { x = 100 + p.x * c - p.y * s, y = -40 + p.x * s + p.y * c, z = 5 + p.z } end
  local nodes = {}
  for _, k in ipairs({ 'ref', 'x', 'y' }) do nodes[spot[k].name] = { jbeam = spot[k].pos, world = world(spot[k].pos) } end
  local shift = { x = 0.02, y = 0, z = 0 }
  local boxes = {}
  for _, cr in ipairs({ { 1, 1 }, { dash.COLS, 1 }, { 1, dash.ROWS }, { dash.COLS, dash.ROWS } }) do
    boxes['cep_' .. cr[1] .. '_' .. cr[2]] = world(v.add(dash.cellCentre(centre, yaw, cr[1], cr[2]), shift))
  end
  local off, spread = live.measure(spot, centre, yaw, nodes, boxes)
  assert(off and near(off.x, 0.02, 1e-6) and near(off.y, 0, 1e-6) and near(off.z, 0, 1e-6) and spread < 1e-6)
  -- kept for the model; the next part moves the boxes and buttons back, not the phone
  dash.setFix('pigeon', v.sub({ x = 0, y = 0, z = 0 }, off))
  local part = dash.partFor('pigeon')
  local plain = dash.buildPart(spot)
  assert(near(part.triggers2[2][11].baseTranslationGlobal.x, plain.triggers2[2][11].baseTranslationGlobal.x - 0.02, 1e-4))
  assert(near(part.triggers2[#part.triggers2][11].baseTranslationGlobal.x, plain.triggers2[#plain.triggers2][11].baseTranslationGlobal.x - 0.02, 1e-4))
  assert(part.flexbodies[2][4].pos.x == plain.flexbodies[2][4].pos.x, 'the phone stays')
  -- rebuilt with the fix, the game's 2 cm shift puts the boxes back on the screen: nothing left to fix
  for name, _ in pairs(boxes) do
    local cc, rr = name:match('^cep_(%d+)_(%d+)$')
    boxes[name] = world(v.add(v.add(dash.cellCentre(centre, yaw, tonumber(cc), tonumber(rr)), dash.fixOf('pigeon')), shift))
  end
  local again = live.measure(spot, centre, yaw, nodes, boxes)
  assert(v.len(again) < 1e-4, 'on the screen after the fix')
  dash.load()
  assert(near(dash.fixOf('pigeon').x, -0.02, 1e-4), 'kept through a restart')
  dash.setSpot('pigeon', spot)
  assert(dash.fixOf('pigeon').x == 0, 'measured again: checked again')
  assert(dash.cleanFix({ x = 1, y = 0, z = 0 }).x == 0, 'a wild fix is dropped')
  -- labels and the hidden grid on the trigger objects
  local trig = { cep_1_1 = {}, cep_2_1 = {}, ceb_l1 = {}, ceb_r3 = {} }
  assert(live.hideGrid(trig) == 2 and trig.cep_1_1.visibleDistance == live.GRID_SEEN and live.GRID_SEEN > 0 and live.GRID_SEEN < 0.005)
  live.applyLabels(trig, { l1 = 'Accept the order' })
  assert(trig.ceb_l1.label == 'Accept the order' and trig.ceb_l1.visibleDistance == live.BUTTON_SEEN)
  assert(trig.ceb_r3.label == '' and trig.ceb_r3.visibleDistance == live.GRID_SEEN, "nothing to do: no label, drawn only when aimed at")
  reset(nil)
end)


test('a car with the phone: grid hidden and labels set once it is in, checked only when the phone is not moving', function()
  local live = require('cargoEarth/dashlive')
  live.forget()
  local objs = { cep_1_1 = {}, ceb_l1 = {}, ceb_r1 = {} }
  local rows = { [0] = { name = 'cep_1_1' }, [1] = { name = 'ceb_l1' }, [2] = { name = 'ceb_r1' } }
  local byIdx = { [0] = objs.cep_1_1, [1] = objs.ceb_l1, [2] = objs.ceb_r1 }
  local oldGet, oldVm, oldVT = getObjectByID, core_vehicle_manager, VehicleTrigger
  getObjectByID = function(id) return id == 9 and { getTrigger = function(_, t) return byIdx[t] end } or nil end
  core_vehicle_manager = { getVehicleData = function() return { vdata = { triggers = rows, nodes = {} } } end }
  VehicleTrigger = { enabled = true }
  local place = { centre = { x = 0, y = 0, z = 1 }, yaw = 0 }
  live.started(9, nil, { r1 = 'Scroll up' }, place)
  assert(live.busy(9))
  local checked = 0
  local realCheck = live.check
  local gotPlace
  live.check = function(...) checked = checked + 1 gotPlace = select(7, ...) return 'ok' end
  live.tick(1, 9, 'pigeon', nil, function() return true end)
  assert(objs.cep_1_1.visibleDistance == nil, 'waits a moment after the screen starts')
  live.tick(1, 9, 'pigeon', nil, function() return true end)
  assert(objs.cep_1_1.visibleDistance == live.GRID_SEEN and objs.ceb_r1.label == 'Scroll up' and objs.ceb_l1.visibleDistance == live.GRID_SEEN)
  assert(checked == 0 and live.busy(9), 'the phone is about to move: no check yet')
  live.tick(0.25, 9, 'pigeon', nil, function() return false end)
  assert(checked == 1 and not live.busy(9), 'checked once')
  assert(gotPlace == place, 'measured against where this car was built, not a later nudge')
  live.setLabels(9, { l1 = 'Accept the order' })
  assert(live.busy(9))
  live.tick(0.25, 9, 'pigeon')
  assert(objs.ceb_l1.label == 'Accept the order' and objs.ceb_r1.label == '' and checked == 1)
  assert(not live.busy(5), 'another car: nothing to do')
  live.check = realCheck
  getObjectByID, core_vehicle_manager, VehicleTrigger = oldGet, oldVm, oldVT
  live.forget()
end)

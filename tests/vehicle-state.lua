-- Validate the VM boundary and orientation handling without a running BeamNG process.
local saved = {obj=obj, beamstate=beamstate, v=v, quatFromDir=quatFromDir, vec3=vec3, tableSizeC=tableSizeC,
  jsonReadFile=jsonReadFile, jsonWriteFile=jsonWriteFile, controller=controller}
local file, heading, calls, message = nil, 1, 0, ''
vec3 = function(value)
  return {x=value[1], y=value[2], z=value[3], toTable=function(self) return {self.x,self.y,self.z} end}
end
local rotation = {}
rotation.__index = rotation
rotation.__mul = function(q,p)
  return vec3(q.sign == 1 and {p.x,p.y,p.z} or {-p.x,-p.y,p.z})
end
rotation.inversed = function(self) return self end
quatFromDir = function() return setmetatable({sign=heading},rotation) end
tableSizeC = function(t) return #t end
obj = {getDirectionVector=function() end, getDirectionVectorUp=function() end, getID=function() return 12 end,
  queueGameEngineLua=function(_,command) message=command end}
v = {data={vehicleDirectory='vehicles/test/',nodes={1},beams={1}}}
jsonWriteFile = function(_,data) file=data return true end
jsonReadFile = function() return file end
beamstate = {save=function()
  file={format='v2',vehicleDirectory=v.data.vehicleDirectory,nodeCount=1,beamCount=1,
    nodes={{{2,3,4}}},beams={{1.1,true,0.7}},luaState='saved mechanical state'}
end,load=function()
  calls=calls+1
  assert(file.nodes[1][1][1]==-2 and file.nodes[1][1][2]==-3)
  assert(file.beams[1][2] and file.beams[1][3]==0.7 and file.luaState=='saved mechanical state')
end}
-- door latches: the hood was open when saved, the doors shut; loading the state makes them all come loose
local resets, impulses = {}, {}
local function latch(name, groupState)
  local c = {name=name, state=groupState}
  c.getGroupState = function() return c.state end
  c.reset = function() resets[name] = (resets[name] or 0) + 1 if name ~= 'tailgate' then c.state = 'autoCoupling' end end
  c.setState = function(data) impulses[name] = data[name .. '_groupState'] end
  return c
end
local doors, hood, tailgate = latch('doors', 'attached'), latch('hood', 'detached'), latch('tailgate', 'attached')
local broken = latch('trunk', 'broken')
controller = {getControllersByType=function(kind) assert(kind == 'advancedCouplerControl') return {doors, hood, tailgate, broken} end}
local state=dofile('mod/cargo_earth/lua/vehicle/extensions/cargoEarth/vehicleState.lua')
state.run('capture','snapshot.json',1)
assert(file.cargoEarthLocalNodes and message:find('true'))
assert(file.cargoEarthLatches.doors == 'attached' and file.cargoEarthLatches.hood == 'detached')
heading=-1
-- the fresh car has everything latching; the load then lets go of every latch
for _, c in ipairs({doors, hood, tailgate}) do c.state = 'autoCoupling' end
local load = beamstate.load
beamstate.load = function(...) load(...) for _, c in ipairs({doors, hood, tailgate, broken}) do c.state = 'detached' end end
state.run('restore','snapshot.json',2)
assert(calls==1 and message:find('true'))
assert(resets.doors == 1 and doors.state == 'autoCoupling', 'shut doors are latched again')
assert(not resets.hood and hood.state == 'detached', 'a hood saved open stays open')
assert(not resets.trunk, 'a latch broken when saved stays broken')
state.updateGFX(0.1)
assert(resets.tailgate == 1 and impulses.tailgate == 'attached', 'a latch reset cannot shut gets the close impulse')
for _ = 1, 10 do state.updateGFX(0.1) end
assert(resets.tailgate == 1, 'gives up after a few tries')
for _ = 1, 40 do state.updateGFX(0.1) end
local before = resets.doors
doors.state = 'detached'
state.updateGFX(0.1)
assert(resets.doors == before, 'nothing is latched once the window is over')
-- an older snapshot without latch states: what the fresh car latches stays latched
file.cargoEarthLatches = nil
heading = 1
resets = {}
for _, c in ipairs({doors, hood, tailgate}) do c.state = 'autoCoupling' end
broken.state = 'broken'
state.run('restore','snapshot.json',4)
assert(resets.doors == 1 and resets.hood == 1 and not resets.trunk)
for _ = 1, 40 do state.updateGFX(0.1) end
-- a latch the load let go of while its controller still says attached (player report 2026-11-24: the door could
-- never be shut again): its couplers are let go, then its controller is reset like on a fresh spawn
do
  local detached = {}
  obj.detachCoupler = function(_, cid, force) detached[#detached + 1] = cid assert(force == 0) end
  v.data.doorsRear = {couplerNodes = {{'cid1', 'cid2', 'couplingStartRadius'}, {'rl1', 'rl2', 0.05}, {'rr1', 'rr2', 0.05}}}
  beamstate.nodeNameMap = {rl1 = 41, rr1 = 42, rl2 = 51, rr2 = 52}
  local savedTFHT = tableFromHeaderTable
  tableFromHeaderTable = function(t)
    local out = {}
    for i = 2, #t do local row = {} for k, key in ipairs(t[1]) do row[key] = t[i][k] end out[#out + 1] = row end
    return out
  end
  local rear = latch('doorsRear', 'attached')
  controller = {getControllersByType=function() return {rear, broken} end}
  file.cargoEarthLatches = {doorsRear = 'attached', trunk = 'broken'}
  resets = {}
  beamstate.load = function(...) load(...) end   -- the controller keeps saying attached
  state.run('restore','snapshot.json',5)
  assert(#detached == 2 and detached[1] == 41 and detached[2] == 42, 'its couplers are let go')
  assert(not resets.doorsRear, 'the reset waits for the release')
  state.updateGFX(0.1)
  assert(not resets.doorsRear)
  state.updateGFX(0.15)
  assert(resets.doorsRear == 1 and rear.state == 'autoCoupling', 'then it latches again like on a fresh spawn')
  assert(not resets.trunk, 'a latch broken when saved is left alone')
  impulses = {}
  state.updateGFX(0.6)
  assert(impulses.doorsRear == 'attached', 'a door saved hanging open (an older broken save) is pushed shut')
  for _ = 1, 40 do state.updateGFX(0.1) end
  assert(resets.doorsRear == 1)
  -- later (a contract taken, player report 2026-11-26): the controller says attached, but a pair is 30 cm apart
  rear.state = 'attached'
  resets, detached = {}, {}
  obj.nodeLength = function(_, a, b) return (a == 41 and b == 51) and 0.3 or 0.005 end
  state.updateGFX(0.5)
  assert(#detached == 0, 'one look is not enough')
  state.updateGFX(0.5)
  assert(#detached == 2 and not resets.doorsRear, 'a loose latch is let go first')
  state.updateGFX(0.5)
  assert(resets.doorsRear == 1, 'then reset, so a click shuts the door again')
  rear.state = 'attached'
  obj.nodeLength = function() return 0.005 end
  resets, detached = {}, {}
  for _ = 1, 10 do state.updateGFX(0.5) end
  assert(#detached == 0 and not resets.doorsRear, 'a latched door is left alone')
  obj.nodeLength = nil
  tableFromHeaderTable, obj.detachCoupler, v.data.doorsRear, beamstate.nodeNameMap = savedTFHT, nil, nil, nil
end
beamstate.load = load
-- a parts change (Jan, 2026-11-26): the old build's damage goes back onto the parts that stayed, a swapped part
-- stays new. Old build: body nodes b1, b2 and the aero kit's a1; new build: b1, b2 and a box's x1 (other numbers).
do
  local nodesOld = { {cid=0, name='b1', partOrigin='body'}, {cid=1, name='a1', partOrigin='aero'}, {cid=2, name='b2', partOrigin='body'} }
  local beamsOld = { {cid=0, id1=0, id2=2, partOrigin='body'}, {cid=1, id1=0, id2=1, partOrigin='aero'} }
  local nodesNew = { {cid=0, name='x1', partOrigin='box'}, {cid=1, name='b1', partOrigin='body'}, {cid=2, name='b2', partOrigin='body'},
    {cid=3, name='x2', partOrigin='box'} }
  local beamsNew = { {cid=0, id1=0, id2=3, partOrigin='box'}, {cid=1, id1=1, id2=2, partOrigin='body'} }
  local function index(list) local t = {} for _, x in ipairs(list) do t[x.cid] = x end return t end
  local setPos, setLen, broke, deformed, committed, fullLoads = {}, {}, {}, {}, 0, 0
  obj.setNodePosition = function(_, cid, p) setPos[cid] = p end
  obj.setNodeMass = function() end
  obj.setBeamLength = function(_, cid, l) setLen[cid] = l end
  obj.breakBeam = function(_, cid) broke[cid] = true end
  obj.commitLoad = function() committed = committed + 1 end
  v.data.nodes, v.data.beams = index(nodesOld), index(beamsOld)
  tableSizeC = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
  heading = 1
  beamstate.save = function()
    file = {format='v2', vehicleDirectory=v.data.vehicleDirectory, nodeCount=3, beamCount=2,
      nodes={{{1,1,1}}, {{9,9,9}}, {{2,2,2}}}, beams={{1.5,true,0.4}, {0.9,false,0.8}}, luaState='old'}
  end
  beamstate.load = function() fullLoads = fullLoads + 1 end
  beamstate.onBeamDeformed = function(cid, r) deformed[cid] = r end
  controller = {getControllersByType=function() return {} end}
  state.run('capture','snapshot.json',6)
  assert(file.cargoEarthKeys and file.cargoEarthKeys.nodes[2] == 'a1|aero' and file.cargoEarthKeys.beams[1] == 'b1|b2|body')
  v.data.nodes, v.data.beams = index(nodesNew), index(beamsNew)
  state.run('restore','snapshot.json',7)
  assert(message:find('true') and fullLoads == 0 and committed == 1, 'another build is loaded part by part')
  assert(setPos[1] and setPos[1].x == 1 and setPos[2] and setPos[2].x == 2, 'the body keeps its dents')
  assert(not setPos[0] and not setPos[3], 'the new box stays new')
  assert(setLen[1] == 1.5 and broke[1] and deformed[1] == 0.4, 'the body beam keeps its damage')
  assert(not setLen[0] and not broke[0], 'the new part beam is untouched')
  -- raised off the ground (Codex on #216): the new box is raised with the kept body, so nothing stretches
  setPos = {}
  obj.getNodePosition = function(_, cid) return { x = cid, y = 0, z = 5 } end
  state.partialLoad({ cargoEarthKeys = file.cargoEarthKeys, nodes = { {{1,1,1}} }, beams = {} }, 0.2)
  assert(setPos[1] and setPos[1].x == 1, 'the kept node goes where saved')
  assert(setPos[0] and math.abs(setPos[0].z - 5.2) < 1e-6 and setPos[3] and math.abs(setPos[3].z - 5.2) < 1e-6,
    'the new part nodes rise by the lift')
  assert(setPos[2] and math.abs(setPos[2].z - 5.2) < 1e-6, 'a node with no saved row rises with the car')
  obj.getNodePosition = nil
  -- the same build again is a full load
  v.data.nodes, v.data.beams = index(nodesOld), index(beamsOld)
  state.run('capture','snapshot.json',8)
  state.run('restore','snapshot.json',9)
  assert(fullLoads == 1)
  obj.setNodePosition, obj.setNodeMass, obj.setBeamLength, obj.breakBeam, obj.commitLoad = nil, nil, nil, nil, nil
  v.data.nodes, v.data.beams = {1}, {1}
  tableSizeC = function(t) return #t end
  file.cargoEarthKeys = nil
  beamstate.save, beamstate.load, beamstate.onBeamDeformed = saved.beamstateSave or beamstate.save, load, nil
end
-- unnamed wheel nodes (player report 2026-12-01: wheels off after the parts shop): the game's generated wheel nodes
-- have no name, so a tyre part's nodes share one key; they pair up by their order, each onto its own node
do
  local n = state.numbered({ 'nil|tyre', 'b1|body', 'nil|tyre', 'nil|tyre' })
  assert(n[1] == 'nil|tyre#1' and n[2] == 'b1|body#1' and n[3] == 'nil|tyre#2' and n[4] == 'nil|tyre#3')
  local setPos = {}
  obj.setNodePosition = function(_, cid, p) setPos[cid] = p end
  obj.setNodeMass, obj.setBeamLength, obj.breakBeam, obj.commitLoad = function() end, function() end, function() end, function() end
  -- new build: an engine node first (a swapped engine), then the same body and tyre
  v.data.nodes = { [0] = {cid=0, partOrigin='engine2'}, [1] = {cid=1, name='b1', partOrigin='body'},
    [2] = {cid=2, partOrigin='tyre'}, [3] = {cid=3, partOrigin='tyre'}, [4] = {cid=4, partOrigin='tyre'} }
  v.data.beams = {}
  state.partialLoad({ cargoEarthKeys = { nodes = { 'nil|tyre', 'b1|body', 'nil|tyre', 'nil|tyre' }, beams = {} },
    nodes = { {{10,0,0}}, {{20,0,0}}, {{30,0,0}}, {{40,0,0}} }, beams = {} }, 0)
  assert(not setPos[0], 'the new engine stays new')
  assert(setPos[1].x == 20 and setPos[2].x == 10 and setPos[3].x == 30 and setPos[4].x == 40,
    'each wheel node onto its own node: ' .. tostring(setPos[2] and setPos[2].x) .. ' ' .. tostring(setPos[4] and setPos[4].x))
  obj.setNodePosition, obj.setNodeMass, obj.setBeamLength, obj.breakBeam, obj.commitLoad = nil, nil, nil, nil, nil
  v.data.nodes, v.data.beams = {1}, {1}
end
-- a drivable repair or a fitted spare (cargoEarth/repairs): the skipped parts' nodes and beams stay as new
do
  local setPos, broke = {}, {}
  obj.setNodePosition = function(_, cid, p) setPos[cid] = p end
  obj.setNodeMass, obj.setBeamLength, obj.commitLoad = function() end, function() end, function() end
  obj.breakBeam = function(_, cid) broke[cid] = true end
  v.data.nodes = { [0] = {cid=0, name='e1', partOrigin='pigeon_engine'}, [1] = {cid=1, name='b1', partOrigin='pigeon_body'},
    [2] = {cid=2, partOrigin='tire_F'} }
  v.data.beams = { [0] = {cid=0, id1=0, id2=1, partOrigin='pigeon_engine'}, [1] = {cid=1, id1=1, id2=2, partOrigin='pigeon_body'} }
  assert(state.keyPart('e1|pigeon_engine#2') == 'pigeon_engine' and state.keyPart('a|b|tire_F') == 'tire_F', 'key part')
  state.partialLoad({ cargoEarthKeys = { nodes = { 'e1|pigeon_engine', 'b1|pigeon_body', 'nil|tire_F' },
      beams = { 'e1|b1|pigeon_engine', 'b1|nil|pigeon_body' } },
    nodes = { {{10,0,0}}, {{20,0,0}}, {{30,0,0}} }, beams = { {1, true, 0}, {1, true, 0} } }, 0,
    { pigeon_engine = true, tire_F = true })
  assert(not setPos[0] and not setPos[2] and setPos[1].x == 20, 'engine and tyre stay new, the body keeps its dent')
  assert(not broke[0] and broke[1], 'only the body beam breaks again')
  obj.setNodePosition, obj.setNodeMass, obj.setBeamLength, obj.breakBeam, obj.commitLoad = nil, nil, nil, nil, nil
  v.data.nodes, v.data.beams = {1}, {1}
end
-- a skip restore on an unchanged build still brings back the rest of the lua state (Codex)
do
  local imported
  local savedImport = importPersistentData
  importPersistentData = function(s) imported = s end
  file = {format='v2',vehicleDirectory=v.data.vehicleDirectory,nodeCount=1,beamCount=1,cargoEarthLocalNodes=true,
    nodes={{{2,3,4}}},beams={{1.1,false,0}},luaState='engine state',cargoEarthKeys={nodes={'n|pigeon_body'},beams={'n|n|pigeon_body'}},
    cargoEarthSkip={tire_F=true}}
  v.data.nodes = { {cid=0, name='n', partOrigin='pigeon_body'} }
  v.data.beams = { {cid=0, id1=1, id2=1, partOrigin='pigeon_body'} }
  obj.setNodePosition, obj.setNodeMass, obj.setBeamLength, obj.breakBeam, obj.commitLoad = function() end, function() end, function() end, function() end, function() end
  local loads = calls
  state.run('restore','snapshot.json',9)
  assert(imported == 'engine state' and calls == loads and message:find('true'), 'partial restore keeps the lua state')
  -- a drivable repair mended the engine: its saved lua state stays away (Codex)
  imported = nil
  file.luaState, file.cargoEarthSkip, file.cargoEarthFreshLua = 'engine state', {pigeon_engine=true}, true
  for _ = 1, 40 do state.updateGFX(0.1) end
  state.run('restore','snapshot.json',10)
  assert(imported == nil and calls == loads, 'drivable repair keeps the mended engine state fresh')
  importPersistentData = savedImport
  obj.setNodePosition, obj.setNodeMass, obj.setBeamLength, obj.breakBeam, obj.commitLoad = nil, nil, nil, nil, nil
  v.data.nodes, v.data.beams = {1}, {1}
  for _ = 1, 40 do state.updateGFX(0.1) end
end
-- the car side's report: engine flags, wheels in the breakdown order, parts to replace, every part, the spare
do
  local savedDT, savedW, savedPT, savedPC = damageTracker, wheels, powertrain, partCondition
  damageTracker = { getDamage = function(g, n)
    return (g == 'engine' and n == 'radiatorLeak') or (g == 'wheels' and n == 'brakeRR') or (g == 'powertrain' and n == 'driveshaft') end }
  wheels = { wheels = { [1] = { name = 'FR', isTireDeflated = true }, [0] = { name = 'FL' }, [2] = { name = 'RR' } } }
  powertrain = { getDevices = function() return { driveshaft = {}, mainEngine = {} } end }
  v.data.activeParts = { ['/a/'] = 'pigeon_body', ['/b/'] = 'pigeon_bumper_F', ['/c/'] = 'pigeon_sparetire' }
  partCondition = { getConditions = function() return { ['/b/'] = { visualState = { jbeam = { needsReplacement = true } } },
    ['/a/'] = { visualState = { jbeam = {} } } } end }
  local r = state.report()
  assert(#r.engine == 1 and r.engine[1] == 'radiatorLeak', 'engine flags')
  assert(r.wheels[1].name == 'FL' and r.wheels[2].flat and r.wheels[3].brake, 'wheels sorted like the breakdowns count them')
  assert(#r.devices == 1 and r.devices[1] == 'driveshaft', 'broken powertrain device')
  assert(#r.replace == 1 and r.replace[1] == 'pigeon_bumper_F' and #r.parts == 3, 'parts to replace and all parts')
  damageTracker, wheels, powertrain, partCondition = savedDT, savedW, savedPT, savedPC
  v.data.activeParts = nil
end
-- the oil top-up finds the engine's oil among the thermals module's upvalues
do
  local fluidReservoirs = { oil = { currentMass = 1, initialMass = 4.35 } }
  local thermals = { setPartConditionRadiator = function() return fluidReservoirs end }
  local savedPT = powertrain
  powertrain = { getDevicesByType = function() return { { thermals = thermals } } end }
  if debug and debug.getupvalue then
    assert(state.topUpOil() and fluidReservoirs.oil.currentMass == 4.35 and message:find('true'), 'sump filled')
  end
  powertrain = savedPT
end
-- busted tyres on loading (player report 2026-11-27): the saved shape is raised until no wheel node is below where
-- it stands now, so no tyre lands inside the ground
do
  local now = { [0] = 0.30, [1] = 0.30, [2] = 1.0 }   -- two wheel nodes on the ground, one body node
  obj.getNodePosition = function(_, cid) return { z = now[cid] } end
  state.wheelSet = { [0] = true, [1] = true }
  local snap = { nodes = { {{0, 0, 0.30}}, {{0, 0, 0.18}}, {{0, 0, 0.9}} } }   -- one wheel 12 cm lower than now
  local lift = state.liftOffGround(snap, function(i) return i - 1 end)
  assert(math.abs(lift - 0.15) < 1e-6, 'raised by the deepest wheel plus 3 cm: ' .. lift)
  assert(math.abs(snap.nodes[2][1][3] - 0.33) < 1e-6 and math.abs(snap.nodes[3][1][3] - 1.05) < 1e-6, 'the whole car moves')
  snap = { nodes = { {{0, 0, 0.40}}, {{0, 0, 0.35}}, {{0, 0, -3}} } }   -- wheels above the ground; a body node low
  assert(state.liftOffGround(snap, function(i) return i - 1 end) == 0 and snap.nodes[1][1][3] == 0.40,
    'wheels already clear: nothing moves (body nodes do not count)')
  snap = { nodes = { {{0, 0, -5}} } }
  assert(math.abs(state.liftOffGround(snap, function(i) return i - 1 end) - 1.53) < 1e-6, 'never more than 1.5 m')
  snap = { nodes = { {{0, 0, -5}} } }
  assert(state.liftOffGround(snap, function() return nil end) == 0, 'a node the build no longer has is skipped')
  obj.getNodePosition, state.wheelSet = nil, {}
end
file.nodeCount=2
state.run('restore','snapshot.json',3)
assert(calls==3 and message:find('false'), 'a different vehicle structure must reject the snapshot')
obj,beamstate,v,quatFromDir,vec3,tableSizeC,jsonReadFile,jsonWriteFile =
  saved.obj,saved.beamstate,saved.v,saved.quatFromDir,saved.vec3,saved.tableSizeC,saved.jsonReadFile,saved.jsonWriteFile
controller = saved.controller
print('Vehicle snapshots: node orientation, broken beams, mechanical state, door latches and incompatible structure checked')

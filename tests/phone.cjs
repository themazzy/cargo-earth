const fs = require('node:fs')
const vm = require('node:vm')
const assert = require('node:assert/strict')
let directive
const audios = []
const commands = []
const timers = [], destroy = [], pending = [], watches = {}, later = []
let localStorage
let now = 0, hold = false, answer = {screen: 'offline'}, digests = 0
vm.runInNewContext(fs.readFileSync('mod/cargo_earth/ui/modules/apps/CargoEarthPhone/app.js', 'utf8'), {
  angular: { module: () => ({ directive: (name, factory) => { directive = factory[factory.length - 1]() } }) },
  bngApi: { serializeToLua: JSON.stringify, engineLua: (command, callback) => {
    // BeamNG runs a command without a callback as a Lua statement: an expression like ours would not run at all
    assert(typeof callback === 'function', 'engineLua without a callback never runs: ' + command)
    commands.push(command); if (hold) pending.push(callback); else callback(JSON.parse(JSON.stringify(answer))) } },
  Date: class extends Date { constructor (...a) { super(...(a.length ? a : [now])) } static now () { return now } }, atob, TextEncoder,
  Audio: class { constructor () { this.paused = true; this.attrs = {}; this.on = {}; audios.push(this) } addEventListener (n, f) { this.on[n] = f }
    play () { this.paused = false; this.played = this.src; return {catch () {}} } pause () { this.paused = true }
    getAttribute (n) { return n === 'src' ? this.src : null } removeAttribute () { this.src = undefined } load () {} },
  localStorage: localStorage = { data: {}, getItem (k) { return this.data[k] || null }, setItem (k, v) { this.data[k] = v } },
  setInterval: (fn, interval) => { timers.push({fn, interval}); return timers.length }, clearInterval: () => {}, setTimeout: fn => { later.push(fn); return later.length }, clearTimeout: id => { if (later[id - 1]) later[id - 1] = () => {} }
})
assert(directive.template.includes('ng-click="claimHome()"') && !directive.template.includes('placeSearch'))
assert(directive.template.includes('startCompany'))
// while looking at a car the deal is fixed: no keep-car toggle, no Buy on other rows
assert(directive.template.includes('market.tradeIn > 0 && !g.preview"><input type="checkbox" ng-model="purchase.keep"'), 'keep-car toggle hidden during a preview')
assert(directive.template.includes('<div class="cep-market-actions" ng-if="!g.preview">'), 'listing Buy buttons hidden during a preview')
// Validate template nesting independently of the string concatenation used to author it.
const voids = new Set(['input', 'br', 'img', 'hr', 'meta', 'link'])
const stack = []
for (const tag of directive.template.matchAll(/<(\/?)([a-z][\w-]*)(?:\s+(?:"[^"]*"|'[^']*'|[^'">])*)?\s*\/?\s*>/gi)) {
  const name = tag[2].toLowerCase()
  if (voids.has(name)) continue
  if (tag[1]) assert.equal(stack.pop(), name, `Mismatched closing ${name}`)
  else if (!tag[0].endsWith('/>')) stack.push(name)
}
assert.deepEqual(stack, [])
require('./phone-layout.cjs')(directive)
const ons = {}
const scope = {$evalAsync: fn => { digests++; fn() }, $watch: (name, fn) => { watches[name] = fn }, $on: (name, fn) => { if (name === '$destroy') destroy.push(fn); else ons[name] = fn }}
directive.link(scope)
assert(scope.busStatus({state: 'loading', progress: {queued: 2, loading: 2}}).includes('Queued'))
assert(scope.busStatus({state: 'failed'}).includes('Search failed'))
// any km from the game is rounded on the phone (a raw road length like 0.84466723609193 spilled out of the taxi offer)
assert.equal(scope.fmt.km(0.84466723609193), '0,8 km')
assert.equal(scope.fmt.km(12), '12 km')
assert.equal(scope.fmt.km(123.6), '124 km')
assert.equal(scope.fmt.km(undefined), '–')
assert(scope.busStatus({state: 'old'}).includes('Update'))
assert(scope.busStatus({state: 'ready', lines: [], found: 6, radiusKm: 4, nearestKm: 8.25}).includes('8.3 km'))
assert(scope.busStatus({state: 'ready', lines: [], found: 0}).includes('No lines here'))
assert(scope.busStatus({state: 'ready', lines: [{id: 1}]}).includes('Pick a line'))
scope.pdo('companyGps', 'Dlouhá \"12\"')
assert(commands.some(command => command.includes('pcall(cargoEarth_core.placesDo, ' + JSON.stringify('companyGps') + ', ' + JSON.stringify('Dlouhá \"12\"'))))
scope.places = null
scope.claimHome()
assert(commands.at(-1).includes(JSON.stringify('claimHome')), 'a first home is one press')
scope.places = {home: {name: 'Old'}}
const homeBefore = commands.length
scope.claimHome()
assert(commands.length === homeBefore && scope.homeAsk, 'moving the home asks for a second press')
scope.claimHome()
assert(commands.at(-1).includes(JSON.stringify('claimHome')) && !scope.homeAsk)
scope.openHome()
assert(scope.homeOpen && commands.at(-1).includes('pcall(cargoEarth_core.placesState'), 'the home view loads the home')
scope.places = {capacity: 4, used: 2, homeInfo: {rooms: [{built: true}, {built: false}]}}
assert.equal(JSON.stringify(scope.carSpots()), '[true,true,false,false]')
assert(!scope.allRoomsBuilt())
scope.closeHome()
assert(!scope.homeOpen)
assert(directive.template.includes("pdo('upgradeHome')") && directive.template.includes("pdo('buildRoom', r.id)"))
scope.openCompany()
assert.equal(scope.tab, 'orders', 'The phone stays on Work')
assert.equal(scope.panel, 'companies', 'Company contracts open in the menu window')
assert(commands.at(-1).includes('pcall(cargoEarth_core.placesState'))
scope.setTab('home')
assert.equal(scope.panel, 'home', 'Old tab names open their menu section')
assert(commands.at(-1).includes('pcall(cargoEarth_core.placesState'))
scope.setTab('garage')
scope.gview = 'fleet'
scope.setTab('garage')
assert.equal(scope.gview, 'fleet', 'Reselecting Garage should preserve its subpage')
scope.setTab('career')
scope.setCareerView('money')
assert.equal(scope.careerView, 'money')
assert.equal(scope.panelTitle(), 'Finances')
assert(scope.panelOn('career', 'money') && !scope.panelOn('career', 'map'))
assert(commands.at(-1).includes('pcall(cargoEarth_core.careerState'))
scope.setCareerView('map')
assert(commands.at(-1).includes('pcall(cargoEarth_core.mapState'))
assert(directive.template.includes('class="cep-hmap"') && directive.template.includes('ng-if="!histOsm"'),
  'Delivery map: drop-offs on the OSM map, the plain square without it')
scope.setCareerView('firm')
assert(commands.at(-1).includes('pcall(cargoEarth_core.firmState'))
scope.fdo('found', 'Rychlá "kola"')
assert(commands.some(command => command.includes('pcall(cargoEarth_core.firmDo, "found", ' + JSON.stringify('Rychlá "kola"'))))
scope.openHq()
assert(scope.hqOpen && commands.at(-1).includes('pcall(cargoEarth_core.hqState'))
scope.hdo('upgrade', 'bays')
assert(commands.some(command => command.includes('pcall(cargoEarth_core.hqDo, "upgrade", "bays"')))
scope.hq = {upgrades: [{id: 'bays', level: 1, max: 3}]}
assert.deepEqual(Array.from(scope.pips(scope.up('bays'))), [true, false, false])
assert.equal(scope.range(99).length, 12)
scope.moveHq()
assert(scope.moveAsk, 'Moving the headquarters asks first')
scope.closeHq()
assert(!scope.hqOpen)
scope.setCareerView('money')
assert(directive.template.includes('!g.fuel.station.at || !g.fuel.fill || g.fuel.fill.canCost <= 0'), 'Fuel delivery stays available at a station you cannot pay')
assert(directive.template.includes('"Stops on the way" : "Parcel route" }}</div>'), 'Template is missing the parcel route card')
for (const text of ['Open HQ', 'Found the firm', 'Camera {{', 'class="cehq"', 'Fill up']) {
  assert(directive.template.includes(text), 'Template is missing: ' + text)
}
scope.setTab('home')
scope.s = {screen: 'active', active: {phase: 'toDelivery', to: {name: 'Shop'}}}
assert(scope.showLiveShortcut())
assert.equal(scope.liveDetail(), 'Shop')
scope.openLiveWork()
assert.equal(scope.tab, 'orders')
assert.equal(scope.panel, null, 'Going back to the delivery closes the menu window')
assert(!scope.showLiveShortcut())
scope.setTab('radio')
scope.s = {screen: 'company', company: 'Employer'}
assert(scope.showLiveShortcut())
scope.openLiveWork()
assert.equal(scope.panel, 'companies')
assert(!scope.showLiveShortcut(), 'No shortcut to the page already open')
scope.s = {screen: 'incoming'}
watches['s.screen']('incoming')
assert.equal(scope.tab, 'radio', 'A ringing offer leaves Radio playing on screen')
assert(scope.showLiveShortcut() && scope.liveTitle() === 'New delivery offer', 'the offer bar is on top of Radio')
assert.equal(scope.liveLeft(), null, 'no way left without a job')
scope.s = {screen: 'active', active: {phase: 'toPickup'}, routeLeft: {m: 4300, s: 480}}
assert.equal(JSON.stringify(scope.liveLeft()), JSON.stringify({dist: '4.3 km', time: '8 min'}), 'the work bar shows the way left')
assert.equal(scope.liveLeft(), scope.liveLeft(), 'the same object while it does not change (no digest loops)')
scope.s.routeLeft = {m: 800, imperial: true}
assert.equal(scope.liveLeft().dist, '0.5 mi')
assert(directive.template.includes('cep-live-left'))
// the Map tab: no big work card; one slim line under the turn banner instead (tap: the Work tab)
const tabBefore = scope.tab
scope.tab = 'map'
scope.s = {screen: 'active', active: {phase: 'toPickup', from: {name: 'Pizzeria Roma'}}}
assert(!scope.showLiveShortcut(), 'no work card over the map')
assert.equal(JSON.stringify(scope.mapJob()), JSON.stringify({what: 'Pick up', where: 'Pizzeria Roma'}))
assert.equal(scope.mapJob(), scope.mapJob(), 'the same object while it does not change')
scope.s = {screen: 'incoming'}
assert(scope.mapJob().offer)
scope.s = {screen: 'offline'}
assert.equal(scope.mapJob(), null)
assert(directive.template.includes('<div class="cep-map-head">'))
scope.tab = tabBefore
scope.s = {screen: 'incoming'}
assert.equal(scope.panel, null, 'Incoming work closes the menu window')
// the Menu button opens the last section again and closes the window
scope.openPanel('settings')
scope.togglePanel()
assert.equal(scope.panel, null)
scope.togglePanel()
assert.equal(scope.panel, 'settings')
scope.closePanel()
for (const text of ['class="cem"', 'cem-close', 'Delivery map']) assert(directive.template.includes(text), 'Template is missing: ' + text)
// live map: asks the game only while the Map tab shows; the roads only when the phone has none for this tile
{
  const mapTimer = timers.find(t => t.interval === 50)
  assert(mapTimer, 'the map has its own quick timer')
  const before = commands.length
  mapTimer.fn()
  assert.equal(commands.length, before, 'no map questions on another tab')
  const saved = answer
  answer = {status: 'ok', car: {x: 0, y: 0, h: 0, kmh: 0}, roadsKey: 't1', roads: [0, 0, 10, 0, 1], stops: [], route: [0, 0, 5, 5]}
  scope.setTab('map')
  assert.equal(scope.tab, 'map')
  assert(commands.some(command => command.includes('cargoEarth_core.phoneTab("map")')), 'the other phone follows the Map tab')
  mapTimer.fn()
  assert(commands.at(-1).includes('pcall(cargoEarth_core.phoneMap, null, false, true, false)'), 'the OSM map: no roads, by lat / lon')
  assert.equal(scope.lm.engine, 'osm')
  scope.mapEngine()
  assert.equal(scope.lm.engine, 'sketch')
  now += 300
  mapTimer.fn()
  assert(commands.at(-1).includes('pcall(cargoEarth_core.phoneMap, null, false, false, false)'), 'the simple map: first ask, no roads yet')
  now += 300
  mapTimer.fn()
  assert(commands.at(-1).includes('pcall(cargoEarth_core.phoneMap, "t1", false, false, false)'), 'then the roads key it has')
  scope.mapStats()
  now += 300
  mapTimer.fn()
  assert(commands.at(-1).includes(', true, false, false)'), 'timings only while the readout shows')
  assert(scope.lm.statLines.some(line => line.startsWith('Simple map')), 'the readout says which map')
  scope.mapStats()
  // the whole-route view: only with a route, asks the game for the whole way, and back with the same button
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.hasRoute, true, 'a route: the whole-route button shows')
  scope.mapWhole()
  now += 300
  mapTimer.fn()
  assert(commands.at(-1).includes(', false, false, true); if ok'), 'the whole way is asked for')
  // an ask that never gets an answer (an error in the game's phoneMap used to mean none): asked again after 4 s
  hold = true
  now += 300
  mapTimer.fn()
  const mapAsks = commands.length
  now += 300
  mapTimer.fn()
  assert.equal(commands.length, mapAsks, 'one map ask at a time')
  now += 4000
  mapTimer.fn()
  assert.equal(commands.length, mapAsks + 1, 'a lost map answer is given up')
  pending.splice(0).forEach(cb => cb({_phoneError: 'boom'}))
  hold = false
  now += 300
  mapTimer.fn()
  assert.equal(commands.length, mapAsks + 2, 'and the map keeps asking after an error')
  {
    // a 500 km haul: coarse tiles, never more in view than half the tile cache keeps
    const saved2 = answer
    answer = {...answer, car: {x: 0, y: 0, h: 0, kmh: 0, lat: 50, lon: 14}, whole: {xy: [0, 0, 0, 500000], ll: [50, 14, 54.5, 14]}}
    now += 300
    mapTimer.fn()
    const o = scope.mapOverviewOf({x: 0, y: 0, lat: 50, lon: 14}, 320, 500)
    const tileM = 40075016.686 * Math.cos(o.lat * Math.PI / 180) / Math.pow(2, o.z)
    const reach = Math.sqrt(320 * 320 + 500 * 500) / 2 / o.scale / tileM
    assert(Math.pow(2 * reach + 2, 2) <= 30 / 2 && o.z < 9, 'z' + o.z)
    answer = {...answer, whole: {xy: [0, 0, 0, 800], ll: [50, 14, 50.007, 14]}}
    now += 300
    mapTimer.fn()
    assert.equal(scope.mapOverviewOf({x: 0, y: 0, lat: 50, lon: 14}, 320, 500).z, 14, 'a short route: the close tiles')
    // a short, wide phone (landscape): the route north to south still fills most of the free height, not a sliver
    // under fixed 110 / 76 px margins (players saw it zoom far out)
    answer = {...answer, whole: {xy: [0, 0, 0, 20000], ll: [50, 14, 50.18, 14]}}
    now += 300
    mapTimer.fn()
    const ins = scope.mapInsets(540, 200)
    assert(ins.top <= 200 / 3 && ins.bottom <= 200 / 5, JSON.stringify(ins))
    const wide = scope.mapOverviewOf({x: 0, y: 0, lat: 50, lon: 14}, 540, 200)
    assert(wide.scale * 20000 >= 200 * 0.45, 'the route fills the free height: ' + wide.scale * 20000)
    assert(wide.ox > 540 / 2 && wide.ox < 540 / 2 + 30, 'centred between the left buttons and the edge')
    answer = saved2
  }
  scope.mapWhole()
  assert.equal(scope.lm.overview, false)
  // directions: the next turn, the speed and the way left, in the game's units
  answer = {...answer, routeGps: true, turn: {type: 'turn', modifier: 'left', m: 240, name: 'Dlouha'}, leftM: 2400, leftS: 300,
    car: {x: 0, y: 0, h: 0, kmh: 50}}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.turn.text, 'Turn left onto Dlouha')
  assert.equal(scope.lm.turn.dist, '250 m')
  assert.equal(JSON.stringify(scope.lm.speed), JSON.stringify({v: 50, unit: 'km/h'}))
  assert.equal(JSON.stringify(scope.lm.left), JSON.stringify({dist: '2.4 km', time: '5 min', at: scope.mapArriveText(300)}))
  // the arrival as a clock time: now plus the time left, in the computer's own time
  assert.equal(scope.mapArriveText(31 * 60 + 20, new Date(2026, 10, 25, 22, 0).getTime()), '22:31')
  assert.equal(scope.mapArriveText(3 * 3600, new Date(2026, 10, 25, 22, 5).getTime()), '01:05')
  assert.equal(scope.mapArriveText(0), '')
  // Settings › Clock on 12-hour: arrival times follow it
  scope.ease = {bright: 100, dashBright: 100, still: false, clock12: true}
  assert.equal(scope.mapArriveText(31 * 60 + 20, new Date(2026, 10, 25, 22, 0).getTime()), '10:31 PM')
  assert.equal(scope.mapArriveText(3 * 3600, new Date(2026, 10, 25, 22, 5).getTime()), '1:05 AM')
  scope.ease = {bright: 100, dashBright: 100, still: false, clock12: false}
  // one-tap routes: offered while no job steers the GPS; Home greyed out without a home
  assert.equal(scope.lm.go, null, 'no routes of its own while a job has the GPS')
  answer = {...answer, go: {hq: true}}
  now += 300
  mapTimer.fn()
  assert.equal(JSON.stringify(scope.lm.go), '{"home":false,"hq":true}')
  assert(directive.template.includes('ng-click="mapGo(\'home\')" ng-disabled="!lm.go.home"'))
  scope.mapSet()
  scope.mapGoOpen()
  assert(scope.lm.goOpen && !scope.lm.set, 'one panel at a time')
  const beforeGo = answer
  answer = {ok: true, msg: 'Route set to your headquarters.'}
  commands.length = 0
  scope.mapGo('hq')
  assert(commands[0].includes('pcall(cargoEarth_core.mapGo, "hq")'), commands[0])
  assert.equal(scope.lm.goMsg, 'Route set to your headquarters.')
  later[later.length - 1]()
  assert(!scope.lm.goOpen && !scope.lm.goMsg, 'closes a moment after the route is set')
  answer = {ok: false, msg: 'Your firm has no headquarters yet.'}
  scope.mapGoOpen()
  scope.mapGo('hq')
  assert(scope.lm.goOpen && !scope.lm.goOk, 'a refusal stays to be read')
  scope.mapGoOpen()
  answer = {...beforeGo, go: undefined}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.go, null)
  answer = {...answer, imperial: true, turn: {type: 'roundabout', exit: 2, m: 100}}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.turn.text, 'At the roundabout take exit 2')
  assert.equal(scope.lm.turn.dist, '350 ft')
  assert.equal(JSON.stringify(scope.lm.speed), JSON.stringify({v: 31, unit: 'mph'}))
  assert.equal(scope.lm.left.dist, '1.5 mi')
  // the lanes once the turn is near: bright where the route goes on
  answer = {...answer, imperial: false, turn: {type: 'turn', modifier: 'left', m: 400, lanes: [{ok: true, dir: 'left'}, {dir: 'straight'}]}}
  now += 300
  mapTimer.fn()
  assert.equal(JSON.stringify(scope.lm.turn.lanes.map(l => l.ok)), '[true,false]')
  answer = {...answer, turn: {type: 'turn', modifier: 'left', m: 1400, lanes: [{ok: true, dir: 'left'}, {dir: 'straight'}]}}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.turn.lanes, null, 'far away: no lanes yet')
  assert(directive.template.includes('cep-map-lanes'))
  // the speed like the nav apps: amber just over the limit, red well over; the limit's sign beside it
  const sBefore = scope.s
  scope.s = {...(sBefore || {}), limit: {sign: '50', over: true}}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.speed.over, 'slight')
  scope.s = {...scope.s, limit: {sign: '50', over: true, well: true}}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.speed.over, 'well')
  scope.s = sBefore
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.speed.over, undefined)
  assert(directive.template.includes('cep-limit cep-map-limit" ng-if="s.limit && mapPrefs().speedo"'))
  answer = {...answer, imperial: false, turn: null, routeGps: true, roadsKey: 't1', roads: [0, 0, 10, 0, 1]}
  const asked = commands.length
  mapTimer.fn()
  assert.equal(commands.length, asked, 'at most 4 asks a second')
  scope.mapZoom(-5)
  assert.equal(scope.lm.zoom, 0)
  scope.mapZoom(9)
  assert.equal(scope.lm.zoom, 2)
  answer = {status: 'Load the BeamNG.Earth level'}
  now += 300
  mapTimer.fn()
  assert.equal(scope.lm.note, 'Load the BeamNG.Earth level.')
  answer = saved
  scope.mapEngine()
  assert.equal(scope.lm.engine, 'osm', 'back to the OSM map')
  // without the helper the OSM map is off, and the note says so and can be closed
  answer = {status: 'ok', car: {x: 0, y: 0, h: 0, kmh: 0, lat: 50, lon: 14}, stops: []}
  now += 300
  mapTimer.fn()
  assert(scope.osmMap.failed.includes('helper'), 'no tile address: the OSM map is off')
  now += 300
  mapTimer.fn()
  assert(commands.at(-1).includes(', false, false)'), 'then the simple map asks for roads')
  assert(scope.lm.note.startsWith('Simple map: the OSM map is off'))
  scope.mapNoteClose()
  assert.equal(scope.lm.noteHidden, scope.lm.note, 'closed')
  scope.mapEngine(); scope.mapEngine()
  assert.equal(scope.osmMap.failed, '', 'switching back tries again')
  // the map's ⚙ panel: switches saved by the game, the chime among them
  {
    scope.s = {...(scope.s || {}), mapPrefs: undefined}
    assert.equal(scope.mapPrefs().streets, true, 'defaults before the game answered')
    scope.mapSet()
    assert.equal(scope.lm.set, true)
    scope.mapPref('water')
    assert(commands.at(-1).includes('cargoEarth_core.setMapPref("water", false)'), commands.at(-1))
    assert.equal(scope.mapPrefs().water, false, 'shown at once')
    scope.mapPref('nonsense')
    assert(!commands.at(-1).includes('nonsense'))
    const quiet = !!scope.s.quiet
    scope.mapPref('sound')
    assert.equal(!!scope.s.quiet, !quiet, 'the chime switch is the speedometer\'s')
    scope.mapPref('sound')
    scope.mapSet()
    assert(directive.template.includes('cep-map-set') && directive.template.includes('MAP_PLACES'))
  }
  // tiles come through the game (the UI browser may not ask the helper itself): polled until the helper answered
  {
    const got = []
    answer = {state: 'loading'}
    later.length = 0
    scope.osmMap.xhr('game?z=14&x=8848&y=5550', (status, buf) => got.push([status, buf && Array.from(new Uint8Array(buf))]))
    assert(commands.at(-1).includes('pcall(cargoEarth_core.osmTile, 14, 8848, 5550)'), commands.at(-1))
    assert.equal(got.length, 0, 'still loading')
    answer = {state: 'ok', b64: 'AQID'}
    later.shift()()
    assert.equal(JSON.stringify(got), '[[200,[1,2,3]]]', 'the tile bytes')
    answer = {state: 'error', err: 'HTTP 404'}
    scope.osmMap.xhr('game?z=14&x=1&y=2', (status) => got.push([status]))
    assert.equal(got.at(-1)[0], 404, 'an old helper: too old')
    answer = {state: 'error', err: 'connection refused'}
    scope.osmMap.xhr('game?z=14&x=1&y=3', (status) => got.push([status]))
    assert.equal(got.at(-1)[0], 0, 'no helper: did not answer')
  }
  answer = saved
  scope.setTab('orders')
}
// speeding: one chime each time over the limit, again only after 3 s back under; off when quiet
{
  const pollTimer = timers.find(t => t.interval === 250)
  const saved = answer
  const ask = a => { answer = a; now += 2100; pollTimer.fn() }
  const base = {screen: 'offline'}
  const start = scope.chimes
  ask({...base, limit: {sign: '50', over: true}})
  assert.equal(scope.chimes, start + 1, 'over the limit: a chime')
  ask({...base, limit: {sign: '50', over: true}, clock: 'a'})
  assert.equal(scope.chimes, start + 1, 'still over: no second chime')
  ask({...base, limit: {sign: '50', over: false}})
  ask({...base, limit: {sign: '50', over: true}})
  assert.equal(scope.chimes, start + 1, 'back over within 3 s: quiet')
  ask({...base, limit: {sign: '50', over: false}})
  now += 3500
  ask({...base, limit: {sign: '50', over: false}, clock: 'b'})
  ask({...base, limit: {sign: '50', over: true}})
  assert.equal(scope.chimes, start + 2, 'over again after a while: a chime')
  ask({...base, limit: {sign: '50', over: false}}); now += 3500; ask({...base, clock: 'c'})
  ask({...base, limit: {sign: '50', over: true}, hidden: true})
  assert.equal(scope.chimes, start + 2, 'the floating phone hidden: the dash phone chimes instead')
  ask({...base, limit: {sign: '50', over: true}, clock: 'f'})
  assert.equal(scope.chimes, start + 2, 'shown again while still over: the time over was already marked')
  ask({...base, clock: 'd'}); now += 3500; ask({...base, clock: 'e'})
  ask({...base, limit: {sign: '50', over: true}, quiet: true})
  assert.equal(scope.chimes, start + 2, 'quiet: no chime')
  scope.s = {quiet: true}
  scope.mapQuiet()
  assert(commands.at(-1).includes('setQuiet(false)'), 'tap the speedometer: the chime back on')
  answer = saved
}
// radio: one radio for both phones, kept by the game; the page's player makes the sound
hold = false
scope.setTab('orders')
scope.setTab('radio')
assert.equal(scope.tab, 'radio')
assert(commands.some(command => command.includes('cargoEarth_core.phoneTab("radio")')), 'The game hears which page the phone shows')
assert(commands.at(-1).includes('pcall(cargoEarth_core.radioState'))
const stations = [{id: 'a', name: 'Rádio Jih', url: 'http://a/stream', codec: 'MP3', kbps: 128}, {id: 'b', name: 'Two', url: 'https://b/s', codec: 'OGG'}]
const STREAM = 'http://127.0.0.1:47821/v1/stream?id='
scope.rs = {country: 'CZ', countryName: 'Czechia', state: 'ready', top: stations, near: [], stream: STREAM}
scope.radioPlay(stations[0], stations)
assert.equal(scope.radio.status, 'loading')
assert.equal(scope.radio.station.country, 'CZ')
assert(commands.at(-1).includes('pcall(cargoEarth_core.radioDo, "play", {"id":"a"'), 'The press goes to the game')
scope.radioSkip(1)
assert.equal(scope.radio.station.id, 'b')
scope.radioSkip(1)
assert.equal(scope.radio.station.id, 'a', 'Next wraps around the list')
scope.radioVol(1); scope.radioVol(1)
assert.equal(scope.radio.vol, 0.8)
assert(commands.at(-1).includes('"vol", 0.8'))
scope.radioFav(stations[1], {stopPropagation () {}})
assert(scope.isSaved(stations[1]) && commands.at(-1).includes('"fav", {"id":"b"'))
scope.radioToggle()
assert.equal(scope.radio.status, 'idle')
assert(commands.at(-1).includes('"stop"'))
// the game's answer is what both phones show
answer = {country: 'CZ', top: stations, near: [], stream: STREAM,
  radio: {on: true, station: stations[1], status: 'playing', vol: 0.4, via: 'helper', seq: 7, saved: [stations[0]], mode: 'helper'}}
scope.setTab('orders'); scope.setTab('radio')
assert.equal(scope.radio.status, 'playing')
assert.equal(scope.radio.station.id, 'b')
assert.equal(scope.radio.vol, 0.4)
assert(scope.radio.via === 'helper' && scope.isSaved(stations[0]) && !scope.isSaved(stations[1]))
// the other phone changes the station: the quick poll says so, and this phone asks for the rest
let asking = commands.length
watches['s.radio']({status: 'loading', seq: 8, name: 'Other'})
assert(commands.length > asking && commands.at(-1).includes('pcall(cargoEarth_core.radioState'))
asking = commands.length
watches['s.radio']({status: 'playing', seq: 9, name: 'Two'})
assert.equal(commands.length, asking + 1, 'a new number each time asks again')
watches['s.radio'](undefined)
assert.equal(scope.radio.status, 'idle', 'Nothing plays: the phone shows it stopped')
scope.radioVia('page')
assert(commands.at(-1).includes('"via", "page"'))
scope.radioPlay({id: 'x', name: 'Bad', url: 'javascript:alert(1)'})
assert.equal(scope.radio.status, 'error', 'Only web streams are played')
// The page's player: one on the page, it checks in with the game and plays what the game says the page should play
assert.equal(audios.length, 1, 'one player for the page')
const player = timers.find(timer => timer.interval === 500).fn
answer = {radio: {on: true, mode: 'page', station: stations[0], seq: 3, vol: 0.5}, stream: STREAM}
now += 3000; player()
assert(commands.at(-1).includes('pcall(cargoEarth_core.radioDo, "page", -1, "idle"'))
assert.equal(audios[0].src, STREAM + 'a', 'The game plays the station through the helper, not straight from the web')
assert.equal(audios[0].volume, 0.5)
audios[0].on.playing()
now += 500; player()
assert(commands.at(-1).includes('radioDo, "page", 3, "playing"'), 'it says the sound is on')
audios[0].error = {code: 4}
// a dropped stream is tried again twice, then the game hears of it (and the helper plays the station)
asking = commands.length
audios[0].on.error()
assert(!audios[0].src && commands.length === asking, 'the first drop is not reported')
now += 500; player()
assert(!audios[0].src, 'the check-in waits for the retry')
later.splice(0).forEach(fn => fn())
assert.equal(audios[0].src, STREAM + 'a', 'the same stream is asked again')
audios[0].on.ended()
later.splice(0).forEach(fn => fn())
assert.equal(audios[0].src, STREAM + 'a', 'a live stream that ends has dropped too')
audios[0].on.error()
assert(commands.at(-1).includes('radioDo, "page", 3, "error", "error 4")'), 'the third drop in a row is reported')
later.splice(0).forEach(fn => fn())
answer = {radio: {on: true, mode: 'helper', station: stations[0], seq: 3, vol: 0.5}, stream: STREAM}
now += 500; player()
assert(!audios[0].src, 'the helper plays it: the page stays silent')
answer = {radio: {on: false, mode: 'page', station: stations[0], seq: 3, vol: 0.5}, stream: STREAM}
now += 500; player()
asking = commands.length
now += 500; player()
assert.equal(commands.length, asking, 'with nothing playing the player checks in every 2 s')
now += 2000; player()
assert.equal(commands.length, asking + 1)
// a Work/Radio choice made on the other phone shows here
answer = {screen: 'offline', tab: 'radio'}
scope.setTab('orders')
now += 2000
for (const t of timers.filter(timer => timer.interval === 250)) t.fn()
assert.equal(scope.tab, 'radio', 'the phone follows the page chosen on the other phone')
answer = {screen: 'offline', tab: 'orders'}
scope.setTab('radio')
now += 300
for (const t of timers.filter(timer => timer.interval === 250)) t.fn()
assert.equal(scope.tab, 'radio', 'a choice made here a moment ago is not undone by an older answer')
answer = {screen: 'offline'}
assert(directive.template.includes('radio-browser.info'))
assert.deepEqual(Array.from(scope.workModes, m => m.id), ['courier', 'trucking', 'taxi', 'bus'])
assert.equal(scope.workModeName('taxi'), 'Taxi')
assert(directive.template.includes('chooseWorkMode(\'work\', m.id)'), 'the offline buttons switch the job type')
answer = {screen: 'offline', mode: 'taxi', canSwitch: true, taxi: {eligible: true, seats: 3}}
scope.s = {screen: 'offline', mode: 'trucking', canSwitch: true}
scope.modePicker.work = true
scope.chooseWorkMode('work', 'taxi')
assert(commands.at(-1).includes('pcall(cargoEarth_core.phoneAction, "mode", "taxi")'))
assert.equal(scope.s.mode, 'taxi')
assert(!scope.modePicker.work, 'Choosing a mode closes the dropdown')
const modeCommandCount = commands.length
scope.chooseWorkMode('work', 'taxi')
scope.s.canSwitch = false
scope.chooseWorkMode('work', 'bus')
assert.equal(commands.length, modeCommandCount, 'Active jobs and reselecting the current mode send no switch')
answer = {mode: 'taxi', canSwitch: true, items: []}
scope.st = {mode: 'courier', canSwitch: true}
scope.modePicker.settings = true
scope.chooseWorkMode('settings', 'taxi')
assert(commands.at(-1).includes('pcall(cargoEarth_core.settingsDo, "mode", "taxi")'))
assert.equal(scope.st.mode, 'taxi')
assert(!scope.modePicker.settings)
// Settings > Jobs edits a profile without changing active work; polling preserves unfinished numeric input.
answer = {mode: 'taxi', jobType: 'freight_rigid', jobTypes: [{id: 'freight_rigid', name: 'Own box truck'}], items: [
  {key: 'nearKm', unit: 'km', min: 0.5, max: 200, value: 30},
  {key: 'minKm', unit: 'km', min: 0.5, max: 800, value: 12},
  {key: 'maxKm', unit: 'km', min: 0.5, max: 800, value: 125}
]}
scope.openPanel('settings', 'jobs', true)
assert(scope.jobsSettingsOpen && scope.panelTitle() === 'Jobs settings')
assert.equal(scope.jobTypeName(), 'Own box truck')
scope.jobDraft().minKm = 600
scope.jobDraft().maxKm = 800
scope.openJobsSettings()
assert.equal(scope.jobDraft().maxKm, 800, 'polling must not replace typed input')
assert(scope.jobRangeValid())
scope.saveJobRange()
assert(commands.at(-1).includes('pcall(cargoEarth_core.settingsDo, "jobRange", "freight_rigid", {"nearKm":30,"minKm":600,"maxKm":800})'))
scope.jobDraft().maxKm = 500
assert(!scope.jobRangeValid())
const invalidRangeCommands = commands.length
scope.saveJobRange()
assert.equal(commands.length, invalidRangeCommands)
answer = {...answer, rangeReset: true, rangeChanged: 'freight_rigid'}
scope.resetJobRange()
assert.equal(scope.jobDraft().maxKm, 125, 'successful reset clears the selected draft')
// An untouched draft follows saved values changed elsewhere; another career drops drafts.
answer = {...answer, rangeReset: false, rangeChanged: undefined, careerEpoch: 1}
scope.st = answer
scope.jobDraft()
answer = {...answer, items: answer.items.map(it => it.key === 'maxKm' ? {...it, value: 300} : it)}
scope.st = answer
assert.equal(scope.jobDraft().maxKm, 300, 'untouched draft shows the newly saved value')
scope.jobDraft().maxKm = 400
answer = {...answer, items: answer.items.map(it => it.key === 'maxKm' ? {...it, value: 350} : it)}
scope.st = answer
assert.equal(scope.jobDraft().maxKm, 400, 'typed draft survives a changed saved value')
answer = {...answer, careerEpoch: 2}
scope.st = answer
assert.equal(scope.jobDraft().maxKm, 350, 'another loaded career shows its own saved values')
const maxItem = answer.items.find(it => it.key === 'maxKm')
scope.nudgeDraft(maxItem, 1)
assert.equal(scope.jobDraft().maxKm, 375, 'plus steps by 25 km above 100 km')
scope.jobDraft().maxKm = 100
scope.nudgeDraft(maxItem, -1)
assert.equal(scope.jobDraft().maxKm, 95, 'minus from 100 steps by 5 km')
scope.jobDraft().maxKm = 1
scope.nudgeDraft(maxItem, -1); scope.nudgeDraft(maxItem, -1)
assert.equal(scope.jobDraft().maxKm, 0.5, 'minus stops at the lowest allowed value')
scope.closeJobsSettings()
assert(!scope.jobsSettingsOpen && scope.panelTitle() === 'Settings')
scope.openJobsSettings()
scope.openPanel('garage', undefined, true)
scope.openPanel('settings', undefined, true)
assert(!scope.jobsSettingsOpen, 'Settings menu entry opens general settings')
answer = {screen: 'offline'}
scope.setTab('orders')
scope.setTab('invalid')
assert.equal(scope.tab, 'orders')
assert(directive.template.includes('aria-label="Phone sections"'))
assert(directive.template.includes('Transactions'))
const poll = timers.find(timer => timer.interval === 250).fn
const slow = timers.find(timer => timer.interval === 1000).fn
scope.fold(true)
const before = commands.length
const t0 = now
for (now = t0 + 250; now <= t0 + 10000; now += 250) poll()
assert.equal(commands.length - before, 5, 'Folded phone should poll once every two seconds')
scope.fold(false)
// Open: twice a second; an answer equal to the last one is not handed to Angular (no digest, no redraw).
let asked = commands.length, digested = digests
for (now = t0 + 10250; now <= t0 + 20000; now += 250) poll()
assert.equal(commands.length - asked, 20, 'An open phone polls twice a second')
assert(digests - digested <= 1, 'Unchanged answers must not start a digest')
// The open market updates from active game time without overlapping requests or resetting filters.
scope.panel = 'garage'
scope.gview = 'cars'
scope.cf.kind = 'van'
scope.cf.detail = 17
answer = {cars: [{id: 17, leftS: 3600}], money: 100}
now += 1000; poll()
assert.equal(scope.cars[0].leftS, 3600)
assert.equal(scope.carExpiry(scope.cars[0]), '60:00')
answer.cars[0].leftS = 3599
now += 1000; poll()
assert.equal(scope.carExpiry(scope.cars[0]), '59:59')
assert.equal(scope.cf.kind, 'van')
assert.equal(scope.cf.detail, 17)
scope.panel = null
scope.gview = 'home'
answer = {screen: 'offline'}
let dealerCalls = commands.filter(c => c.includes('garageDealer')).length
now += 1000; poll()
assert.equal(commands.filter(c => c.includes('garageDealer')).length, dealerCalls, 'closed market stops polling')
// Standing in the stop zone the bar fills: four times a second.
answer = {screen: 'active', active: {stop: {inZone: true, frac: 0}}}
now += 500
poll(); now += 250
asked = commands.length
for (let i = 0; i < 8; i++) { answer.active.stop.frac = i / 8; poll(); now += 250 }
assert.equal(commands.length - asked, 8, 'The stop bar polls four times a second')
assert.equal(scope.s.active.stop.frac, 7 / 8, 'A changed answer reaches the phone')
// Clearing the shown state (closing the Menu window) must not make the same answer be ignored.
scope.s = null
now += 500; poll()
assert.equal(scope.s && scope.s.screen, 'active', 'The same answer comes back after the state was cleared')
answer = {screen: 'offline'}
poll(); now += 500; poll()
// A poll whose answer never comes (a Lua error in phoneState used to mean no callback) is given up after 4 s,
// so the phone never freezes; the late answer is ignored, and an error keeps the last good screen
assert(commands.at(-1).includes('pcall(cargoEarth_core.phoneState)'), 'the state call is guarded')
hold = true
now += 500; poll()
const polls = commands.length
now += 1000; poll()
assert.equal(commands.length, polls, 'one poll at a time')
now += 3500; poll()
assert.equal(commands.length, polls + 1, 'a lost answer is given up after 4 s')
pending.shift()({screen: 'stale'})
assert.notEqual(scope.s && scope.s.screen, 'stale', 'a late answer to a given-up poll is ignored')
pending.shift()({_phoneError: 'boom'})
assert.equal(scope.s.screen, 'offline', 'an error keeps the last screen')
now += 500; poll()
assert.equal(commands.length, polls + 2, 'after the error the phone keeps asking')
pending.shift()({screen: 'offline'})
scope.s = {screen: 'offline'}
scope.setTab('career')
// the phone first asks the game to show the Menu window elsewhere (the Menu app); no Menu app here, so it opens on the phone
assert(commands[commands.length - 1].includes('cargoEarth_core.openMenu("career"'))
const start = commands.length
pending.shift()(false)
slow(); slow()
assert.equal(commands.length - start, 1, 'A delayed page response must not create overlapping requests')
// A lost callback must time out, and an old response must not replace a newer page.
now += 6000
slow()
assert.equal(commands.length - start, 2)
pending.shift()({rank: 'stale'})
assert.notEqual(scope.career && scope.career.rank, 'stale')
pending.shift()({rank: 'fresh'})
assert.equal(scope.career.rank, 'fresh')
scope.setTab('garage')
pending.shift()(false)
pending.shift()({_phoneError: 'pricing failed'})
assert(scope.pageErrors.g.includes('pricing failed'))
scope.s = {screen: 'parts'}
scope.retryGarage()
pending.shift()({started: true, parts: {error: 'Unknown part', canBuy: false}})
assert(scope.g.parts && !scope.g.parts.canBuy)
assert.equal(scope.pageErrors.g, null)
assert(directive.template.includes('>Discard<'))
assert.equal(fs.readFileSync('mod/cargo_earth/lua/ge/extensions/cargoEarth/core.lua', 'utf8').match(/M\.VERSION = '([^']+)'/)[1],
  JSON.parse(fs.readFileSync('package.json', 'utf8')).version, 'core.lua VERSION matches package.json (bump both)')
// Settings > Help: the support report carries the phone's own errors
assert(directive.template.includes('Copy support report'))
scope.copyReport()
assert(commands.at(-1).includes('cargoEarth_core.supportReport'))
assert(commands.at(-1).includes('garageState: pricing failed'), 'the phone error from before is in the report request')
pending.shift()({text: 'report', copied: true})
assert.equal(scope.report.text, 'report')
scope.closeReport()
assert.equal(scope.report, null)
// Leave a late response queued to verify teardown.
scope.setTab('career')
for (const fn of destroy) fn()
const stopped = commands.length
now += 10000; poll()
assert.equal(commands.length, stopped)
pending.shift()({rank: 'late response'})
assert.notEqual(scope.career && scope.career.rank, 'late response')
console.log('Phone: navigation, active-work shortcuts, template, Unicode, folded polling, backpressure and teardown verified')
// A phone the game rebuilds (cockpit camera and back, the pause menu) comes back folded if it was folded.
{
  hold = false
  const rebuilt = {$evalAsync: fn => fn(), $watch: (name, fn) => { watches[name] = fn }, $on: () => {}}
  answer = {screen: 'waiting', fold: 'waiting', dark: true}
  const n = timers.length
  directive.link(rebuilt)
  for (const t of timers.slice(n).filter(timer => timer.interval === 250)) t.fn()
  watches['s.screen']('waiting', undefined)
  assert.equal(rebuilt.min, true, 'a rebuilt phone stays folded')
  assert.equal(rebuilt.dark, true, 'dark mode comes from the game')
  rebuilt.s = {screen: 'incoming', fold: 'waiting'}
  watches['s.screen']('incoming', undefined)
  assert.equal(rebuilt.min, false, 'a ring that came while it was hidden opens it')
  assert(commands.at(-1).includes('cargoEarth_core.phoneFold(false'), 'opening tells the game')
  rebuilt.fold(true)
  assert(commands.at(-1).includes('cargoEarth_core.phoneFold(true, "incoming")'), 'folding tells the game with the screen')
  assert(directive.template.includes("sdo(\\'dark\\', !st.dark)") || directive.template.includes("sdo('dark', !st.dark)"), 'Settings has Dark mode')
  // the next rebuild draws its first frame folded and dark, before the game answers (no open, light blip)
  hold = true
  const next = {$evalAsync: fn => fn(), $watch: () => {}, $on: () => {}}
  directive.link(next)
  assert.equal(next.ready, true, 'a rebuilt phone knows how it looked')
  assert.equal(next.min, true, 'first frame folded, as it was folded')
  assert.equal(next.dark, true, 'first frame dark, as it was dark')
  assert.equal(JSON.parse(localStorage.data['cargoEarth.look']).min, true, 'the page storage keeps it too')
  assert(directive.template.includes('ng-if="ready && !min && !menuOnly"'), 'the open phone waits until the look is known')
  pending.length = 0
  hold = false
  // brightness and moving effects: from the game, kept for the first frame; the dash phone has its own brightness
  assert(directive.template.includes('<div class="cep-dim" ng-if="brightNow() < 100"'), 'a dim layer over the phone screen')
  assert(directive.template.includes('<div class="cem-dim" ng-if="brightNow() < 100"'), 'a dim layer over the Menu')
  assert(directive.template.includes('still: ease.still'), 'moving effects can be stopped')
  assert(/\.cep-dim,\.cem-dim\{[^}]*pointer-events:none/.test(fs.readFileSync('mod/cargo_earth/ui/modules/apps/CargoEarthPhone/app.js', 'utf8')), 'taps go through the dim layer')
  assert(/\.cep-screen\{position:relative;isolation:isolate/.test(fs.readFileSync('mod/cargo_earth/ui/modules/apps/CargoEarthPhone/app.js', 'utf8')), 'the phone dimmer stays under the Menu')
  answer = {screen: 'waiting', look: {bright: 60, dashBright: 40, still: true, clock12: true}}
  const lit = {$evalAsync: fn => fn(), $watch: () => {}, $on: () => {}}
  directive.link(lit)
  for (const t of timers.slice(-4)) t.fn()
  assert.equal(lit.brightNow(), 60, 'the floating phone uses its brightness')
  assert.equal(lit.ease.still, true)
  assert.deepEqual(JSON.parse(localStorage.data['cargoEarth.look']).ease, {bright: 60, dashBright: 40, still: true, clock12: true}, 'kept for the first frame')
  const first = {$evalAsync: fn => fn(), $watch: () => {}, $on: () => {}}
  hold = true
  directive.link(first)
  assert.equal(first.brightNow(), 60, 'a rebuilt phone is dim from its first frame')
  pending.length = 0
  hold = false
  console.log('Phone: fold kept across rebuilds, dark mode, brightness, first frame as it looked')
}
// The holder page's own styles must not reuse a class of the phone app's (a fixed .cep-dot squeezed the stop names)
{
  const page = fs.readFileSync('mod/cargo_earth/vehicles/common/cargo_earth_phone/phone.html', 'utf8')
  const app = fs.readFileSync('mod/cargo_earth/ui/modules/apps/CargoEarthPhone/app.js', 'utf8')
  const own = [...page.matchAll(/^\s*\.(cep-[\w-]+)\s*\{/gm)].map(m => m[1])
  assert(own.length > 0)
  for (const c of own) assert(!new RegExp('\\.' + c + '(?![\\w-])').test(app), 'phone.html styles .' + c + ', a class of the phone app')
}
// The Menu window: two copies of the Menu app on the page (a layout reload can leave an old one listening) answer one
// request once, and a window opened anywhere closes the other, so two never lie over each other
{
  const menus = [0, 1].map(() => {
    const on = {}
    const s = {$evalAsync: fn => fn(), $watch: () => {}, $on: (name, fn) => { on[name] = fn }}
    directive.link(s, {attr: () => 'menu', 0: {querySelector: () => null}})
    return {s, on}
  })
  const request = {panel: 'settings', to: 'menu'}
  for (const m of menus) m.on.CargoEarthOpenMenu({}, request)
  assert.equal(menus.filter(m => m.s.panel).length, 1, 'one request opens one window')
  const jobsRequest = {panel: 'settings', view: 'jobs', to: 'menu'}
  for (const m of menus) m.on.CargoEarthOpenMenu({}, jobsRequest)
  assert(menus[0].s.jobsSettingsOpen && menus[0].s.panelTitle() === 'Jobs settings', 'dash shortcut opens the submenu in the Menu host')
  menus[1].s.openPanel('garage', undefined, true)
  assert(!menus[0].s.panel && menus[1].s.panel === 'garage', 'opening a window closes the other one')
  const toggle = {panel: 'toggle', to: 'menu'}
  for (const m of menus) m.on.CargoEarthOpenMenu({}, toggle)
  assert(!menus[0].s.panel && !menus[1].s.panel, 'the Menu button closes the open window, wherever it is')
  // the Menu button reopens the page shown last: the car list while looking at cars
  menus[0].s.openPanel('garage', undefined, true)
  menus[0].s.openCars()
  menus[0].s.look('listing-1')
  assert.equal(menus[0].s.gview, 'cars', 'looking at a car stays on the car list')
  menus[0].s.closePanel()
  const again = {panel: 'toggle', to: 'menu'}
  for (const m of menus) m.on.CargoEarthOpenMenu({}, again)
  assert(menus[0].s.panel === 'garage' && menus[0].s.gview === 'cars', 'the Menu reopens on the car list')
  menus[0].s.openPanel('settings', undefined, true)
  menus[0].s.openPanel('garage', undefined, true)
  assert.equal(menus[0].s.gview, 'home', 'Garage chosen from another section starts on its first page')
}

// a saved career waiting to be loaded: the tabs, Radio and Settings work; the Menu shows only Settings
{
  assert(!/cep-tabs" aria-label="Phone sections" ng-if/.test(directive.template), 'tabs show on the resume screen too')
  assert(directive.template.includes('class="cep-settings-link" title'), 'the settings link shows on the resume screen too')
  assert(directive.template.includes("ng-if=\"tab === 'orders' && s.screen === 'resume'\""), 'the resume card is on Work only')
  const sc = {$evalAsync: fn => fn(), $watch: () => {}, $on: () => {}, menuOnly: true}
  directive.link(sc)
  sc.s = {screen: 'resume'}
  assert(sc.paused())
  sc.openPanel('garage', undefined, true)
  assert.equal(sc.panel, 'settings', 'career sections wait for the save')
  sc.s = {screen: 'offline'}
  sc.openPanel('garage', undefined, true)
  assert.equal(sc.panel, 'garage')
}
// Settings > Restart career: nothing is sent until DELETE is typed; success closes the Menu
{
  assert(directive.template.includes('ng-disabled="restart.word !== st.restartWord" ng-click="restartGo()"'), 'the delete button waits for the word')
  const sc = {$evalAsync: fn => fn(), $watch: () => {}, $on: () => {}, menuOnly: true}
  directive.link(sc)
  sc.st = {canRestart: true, restartWord: 'DELETE'}
  sc.panel = 'settings'
  sc.restartOpen()
  sc.restart.word = 'delete'
  const before = commands.length
  sc.restartGo()
  assert.equal(commands.length, before, 'a wrong word sends nothing')
  sc.restart.word = 'DELETE'
  answer = {restarted: true, restartWord: 'DELETE'}
  sc.restartGo()
  assert(commands.at(-1).includes(JSON.stringify('restart') + ', ' + JSON.stringify('DELETE')), commands.at(-1))
  assert(!sc.restart.open && sc.panel === null, 'the Menu closes on the new start')
  answer = {restartError: 'Type DELETE to confirm. Nothing was deleted.', restartWord: 'DELETE'}
  sc.panel = 'settings'
  sc.restartOpen()
  sc.restart.word = 'DELETE'
  sc.restartGo()
  assert(sc.restart.open && sc.restart.error.includes('Nothing was deleted'))
}
// bus line badges: readable text on any line colour (light lines get dark text; a given text_colour is kept if it reads)
{
  const b = (c, t) => JSON.parse(JSON.stringify(scope.badge(c, t)))
  assert.deepEqual(b('#ffffff', ''), {background: '#ffffff', color: '#111111', 'box-shadow': 'inset 0 0 0 1px rgba(0,0,0,.35)'})
  assert.equal(b('white', undefined).color, '#111111')
  assert.equal(b('#FFF', '#ffffff').color, '#111111', 'white on white is replaced')
  assert.equal(b('#ffff00', '').color, '#111111')
  assert.equal(b('#003399', '').color, '#ffffff')
  assert.equal(b('#e30613', 'yellow').color, '#ffff00', 'own readable text colour kept')
  assert.deepEqual(b(undefined, undefined), {})
  assert.deepEqual(b('not a colour', ''), {})
  assert(directive.template.includes('ng-style="badge(l.colour, l.textColour)"'))
  assert(!/cep-busref" ng-style="[^"]*\{background/.test(directive.template), 'no badge sets only its background')
}
// the six buttons beside the dash phone (and their keys) do what fits the screen shown
{
  const saved = {s: scope.s, tab: scope.tab, panel: scope.panel, min: scope.min, ready: scope.ready}
  const slots = () => Object.keys(scope.sideButtons()).filter(k => k[0] !== 'b').sort().join(' ')
  const bottom = () => Object.keys(scope.sideButtons()).filter(k => k[0] === 'b').sort().map(k => scope.sideButtons()[k].label).join(' ')
  const label = slot => (scope.sideButtons()[slot] || {}).label
  scope.ready = true; scope.min = false; scope.panel = null; scope.tab = 'orders'
  scope.s = {screen: 'incoming', incoming: {}}
  assert.equal(slots(), 'l1 l2')
  assert.equal(label('l1'), 'Accept the order')
  const before = commands.length
  assert(scope.side('l1'))
  assert(commands.slice(before).some(c => c.includes('phoneAction') && c.includes('accept')), 'accepts')
  scope.side('l2')
  assert(commands.at(-1).includes('decline') || commands.slice(before).some(c => c.includes('decline')), 'declines')
  assert(!scope.side('r3'), 'nothing on that one here')
  scope.s = {screen: 'offline'}
  assert.equal(label('l1'), 'Go online')
  scope.s = {screen: 'waiting', online: true}
  assert.equal(label('l1'), 'Go offline')
  scope.s = {screen: 'active', active: {}}
  assert.equal(label('l1'), 'Route to the next stop')
  scope.s = {screen: 'done', done: {}}
  assert.equal(label('l1'), 'Done')
  scope.tab = 'radio'
  scope.radio.station = {id: 'x', name: 'X'}; scope.radio.status = 'idle'
  assert.equal(label('l1'), 'Play the radio')
  assert.equal(label('l3'), 'Next station')
  scope.radio.status = 'playing'
  assert.equal(label('l1'), 'Stop the radio')
  scope.tab = 'map'
  scope.lm.zoom = 1; scope.lm.go = {home: true}
  assert.equal(slots(), 'l1 l2 l3 r1 r2 r3')
  scope.lm.zoom = 0; scope.lm.go = null
  assert.equal(slots(), 'l2 l3', 'zoomed in all the way, and no routes known')
  scope.side('l2')
  assert.equal(scope.lm.zoom, 1, 'zoomed out')
  // the row below the phone switches tabs like the bar at the foot of the screen
  assert.equal(bottom(), 'Work Map Radio Menu')
  scope.side('b3')
  assert.equal(scope.tab, 'radio')
  assert(commands.at(-1).includes('phoneTab') || commands.some(c => c.includes('phoneTab("radio")')), 'the other phone follows')
  scope.side('b2')
  assert.equal(scope.tab, 'map')
  scope.panel = 'garage'
  assert.equal(bottom(), 'Work Map Radio Close the menu')
  assert.equal(label('l1'), 'Close the menu')
  scope.side('l1')
  assert.equal(scope.panel, null)
  scope.min = true
  assert.equal(slots(), '', 'folded: nothing')
  assert.equal(bottom(), '', 'folded: no tabs either')
  scope.min = false
  // a key bound in Controls reaches the floating phone once, however many phone apps listen
  scope.tab = 'orders'; scope.s = {screen: 'incoming', incoming: {}}
  const d = {slot: 'l1'}, n = commands.length
  ons.CargoEarthSide(null, d); ons.CargoEarthSide(null, d)
  assert.equal(commands.slice(n).filter(c => c.includes('accept')).length, 1, 'one press, one accept')
  ons.CargoEarthSide(null, {slot: 'os.exit'})
  ons.CargoEarthHotkey(null, {name: 'fold'})
  assert(scope.min, 'the fold key folds the floating phone')
  scope.fold(false)
  // no marks over the screen: the buttons' labels in the cabin say what they do
  assert(!directive.template.includes('cep-side'))
  Object.assign(scope, saved)
}

// the GPS eta is in seconds and fmt.mins takes minutes (1.3 km showed "About 2 h 11 min", Jan 2026-12-04)
assert(directive.template.includes('fmt.mins(s.active.etaS / 60)'), 'road eta converted from seconds to minutes')
assert(!/fmt\.mins\(s\.active\.etaS\)/.test(directive.template))

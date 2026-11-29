-- The saved damage waits for the world under the car (player report 2026-11-27: tyres burst on a save made off-road).
package.loaded['cargoEarth/settle'] = nil
local settle = require('cargoEarth/settle')
local s = settle.new(0)
local function at(t, info) return settle.ready(s, t, info) end
assert(not at(1, { ready = false, speed = 0, ground = 10 }), 'the world is still loading')
assert(not at(2, { ready = true, speed = 2, ground = 10 }), 'the car still drops or rolls')
assert(not at(3, { ready = true, speed = 0, ground = nil }), 'no ground under the car yet')
assert(not at(4, { ready = true, speed = 0, ground = 10 }))
assert(not at(5, { ready = true, speed = 0, ground = 10.4 }), 'a finer ground tile came in: the wait starts again')
assert(not at(6.5, { ready = true, speed = 0.1, ground = 10.42 }))
local done, why = at(7, { ready = true, speed = 0, ground = 10.41 })
assert(done and why == 'settled', 'still with the same ground for 2 s')
-- a slow creep (4 cm every half second) is still a changing ground
s = settle.new(0)
for i = 0, 8 do assert(not at(1 + i * 0.5, { ready = true, speed = 0, ground = 10 + 0.04 * i }), 'creeping ground ' .. i) end
s = settle.new(0)
done, why = at(30, { ready = false })
assert(done and why == 'timeout', 'never waits more than 30 s')
s = settle.new(0)
assert(not at(1, { ready = true, speed = 0, ground = false }))
assert(at(3, { ready = true, speed = 0, ground = false }), 'no ray cast in the game: only the rest is checked')
local saved = { castRayStatic = castRayStatic, vec3 = vec3 }
castRayStatic, vec3 = nil, nil
assert(settle.groundUnder(1, 2, 3) == false)
vec3 = function(x, y, z) return { x = x, y = y, z = z } end
castRayStatic = function(o, _, len) return o.z - 99.5 <= len and o.z - 99.5 or len end
assert(math.abs(settle.groundUnder(0, 0, 100.3) - 99.5) < 1e-9)
assert(settle.groundUnder(0, 0, 200) == nil, 'nothing within reach')
castRayStatic, vec3 = saved.castRayStatic, saved.vec3
print('Saved damage waits for the world: loading, still car, steady ground, 30 s cap')

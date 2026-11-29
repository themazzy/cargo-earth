-- cargoEarth/settle: is the world under the career car ready for its saved damage to go back on?
-- The saved shape is put onto the car a few seconds after it spawns (core garageTick). If BeamNG.Earth is still loading
-- the ground there, or a finer version of it, the ground can appear around the wheels after the shape is set and burst
-- a tyre (player report, 2026-11-27: a save made off-road in a forest). So the restore waits until Earth says the world
-- is ready (not rebasing), the car has stood still for a moment, and the ground under it has stopped changing. It never
-- waits longer than MAX_WAIT_S: a car that rolls on a slope or a world that keeps loading still gets its damage back.
local M = {}
M.STILL_S = 2          -- the car still and the ground the same this long
M.STILL_MS = 0.3       -- m/s that counts as still
M.GROUND_EPS = 0.05    -- m the ground under the car may move between looks
M.MAX_WAIT_S = 30

function M.new(now) return { started = now } end

-- info: { ready = Earth ready and not rebasing, speed = m/s, ground = z of the ground under the car, nil (nothing
-- loaded there) or false (the game gives no way to look: only the rest is checked) }.
-- Returns true when the damage can go back on (and why: 'settled' or 'timeout').
function M.ready(s, now, info)
  if now - s.started >= M.MAX_WAIT_S then return true, 'timeout' end
  local ground = info and info.ground
  if ground == false then ground = 0 end
  if not (info and info.ready) or (info.speed or 0) > M.STILL_MS or type(ground) ~= 'number' then
    s.since, s.ground = nil, nil
    return false
  end
  -- measured against the ground when the still spell began, so a slow creep over the 2 s counts too (Codex on #222)
  if s.ground and math.abs(ground - s.ground) > M.GROUND_EPS then s.since, s.ground = nil, nil end
  if not s.since then s.since, s.ground = now, ground end
  return now - s.since >= M.STILL_S, 'settled'
end

-- The highest static surface under x, y, z (the car's position) within a few metres, nil (nothing loaded there), or
-- false when there is no ray cast to look with.
function M.groundUnder(x, y, z)
  local cast, v3 = rawget(_G, 'castRayStatic'), rawget(_G, 'vec3')
  if not (cast and v3) then return false end
  if not (x and y and z) then return nil end
  local ok, hit = pcall(cast, v3(x, y, z + 3), v3(0, 0, -1), 10)
  if ok and type(hit) == 'number' and hit >= 0 and hit < 10 then return z + 3 - hit end
end

return M

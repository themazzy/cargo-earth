-- Straps: a load that is a vehicle of its own (a towed car) held on a trailer's deck. Jan, 2026-11-30: always on,
-- but they must break in a crash.
-- BeamNG cannot tie two separate vehicles together: its straps and chains (flatbed coil loads, tilt deck hay bales)
-- are beams inside the trailer's own jbeam, and couplers need matching tagged nodes in both vehicles. So the hold is
-- done from here (cargoEarth/trailers): once the load has settled on the deck its pose there is remembered, and when it
-- shifts more than SLACK_M (or turns more than SLACK_TURN) it is put back and given the trailer's speed.
-- The straps break when the trailer's speed changes faster than BREAK_G across the ground (a crash, not braking), or
-- when the load is knocked further than BREAK_M at once. It then rides loose, as tow jobs did before.
-- Pure rules: no game calls here.
local M = {}

M.SETTLE_S = 2.0      -- seconds after loading before the pose is taken (the car settles on its suspension first)
M.SLACK_M = 0.08      -- a load may shift this much before the straps pull it back
M.SLACK_TURN = 0.035  -- ...or turn this much (length of the change of its unit direction vectors: about 2 degrees)
M.BREAK_G = 5         -- the trailer's speed changing faster than this (g, along the ground) breaks them
M.BREAK_M = 1.0       -- a load knocked this far from its place at once breaks them
M.LAG_S = 0.2         -- a frame longer than this is a hitch in the game, not a crash: no break then
M.EXCUSE_S = 2.0      -- new damage on the load this long after a hitch, a pull or a restore is not the driver's
M.WINDOW_S = 0.1      -- the trailer's speed change is measured over this much time (a pothole lasts less)

-- What the straps do this frame: 'hold' (in place), 'pull' (put it back) or 'snap' (they break).
-- drift: metres from its place on the deck; turn: how far it turned (as for SLACK_TURN); g: the trailer's
-- deceleration along the ground (nil when unknown); lag: this frame was a hitch in the game.
function M.decide(drift, turn, g, lag)
  if not lag then
    if g and g >= M.BREAK_G then return 'snap' end
    if drift > M.BREAK_M then return 'snap' end
  end
  if drift > M.SLACK_M or turn > M.SLACK_TURN then return 'pull' end
  return 'hold'
end

-- A meter of the trailer's change of speed along the ground. add(dt, vx, vy) returns the g of the change over the
-- last WINDOW_S (nil until it has that much), reset() forgets it (after a teleport or a hitch).
function M.meter()
  local samples = {}
  local m = {}
  function m.reset() samples = {} end
  function m.add(dt, vx, vy)
    if not (dt and dt > 0 and vx and vy) then return nil end
    for _, s in ipairs(samples) do s.age = s.age + dt end
    samples[#samples + 1] = { age = 0, x = vx, y = vy }
    while #samples > 2 and samples[2].age >= M.WINDOW_S do table.remove(samples, 1) end
    local old = samples[1]
    if #samples < 2 or old.age < M.WINDOW_S * 0.5 then return nil end
    local dx, dy = vx - old.x, vy - old.y
    return math.sqrt(dx * dx + dy * dy) / old.age / 9.81
  end
  return m
end

return M

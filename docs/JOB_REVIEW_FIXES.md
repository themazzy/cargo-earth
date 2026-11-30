# Job review fixes (2026-11-30)

Jan's all-job review found where jobs can fail on BeamNG.Earth (report: https://claude.ai/artifact/AAYMEob9a8iwvRNMQKTYv7).
Teleporting with Earth's map during a job stays allowed (Jan: sandbox freedom). The rest is fixed here:

- **Trailers need room (H1).** Every job trailer (company semi trailer at the pickup, Restore trailer, the tow trailer
  brought back, a stock-load swap) checks for vehicles and walls behind the truck, and finds its ground with a ray from
  just above the truck, not from 20 m up (that stopped on roofs and bridges). The ground must be within 3.5 m of the
  truck's height with 4 m of headroom. Without room: "No room for the trailer (...). Pull forward onto open, level ground
  and stop again." A stock-load swap puts the new trailer where the old one stood.
- **Freight follows the real road (H2, `roadfix.lua`).** Freight, tanker and long-haul jobs are planned from the
  straight line x 1.3. Once Earth's GPS knows the road of a leg (a route to that leg's own stop only, judged by how
  much longer the road is than the straight line from where you are), a longer road (over 15 %) adds time, and on the delivery
  leg pay (the distance part, up to twice the planned km; company work keeps its pay). A road 2.5 times the plan or more
  can be cancelled for free.
- **Earth places when the helper is off (M1, `earthplaces.lua`).** With the helper off or failing, BeamNG.Earth's own
  `places()` (modding API 1.4, 3 km) fill the same area slots: restaurants, grocers, fuel stations, taxi destinations,
  workplaces, and other named places as customers (there are no street addresses this way), with the helper's own
  confidence limits and workplace types. Where the depot pack applies (Czechia) it adds no workplaces. When a helper
  area comes, its rows take over the fallback's rows for the same places; fallback places outside it stay.
- **Company vehicles need room (M2).** A bus, coach or company truck replaces your car only with room for its length
  ahead and behind; at a bus depot the player is asked to park in open space and it tries again.
- **Wrecks wait for steady ground (M3).** The broken-down car is put by the road only within 120 m of the pickup or
  below about 30 km/h, after the ground at its spot held still for a second, and it is watched for 3 s after: if Earth
  streams a mesh in and it jumps more than 1 m sideways (2.5 m up or down), it is put back (twice at most; the damage is excused).
- **Unstuck undoes the last knock (M4).** Orders, parcels and taxi passengers get back the condition a knock in the last
  30 s cost them, as bus passengers already did. An order ruined outright is still lost.
- **Coach trip home (M6).** When Earth has not taken you back within 120 s it tries once more; if it still can't, the
  shift is settled where you are and the message says your car is waiting there.
- **Trailer restore (L1).** A lost job trailer is restored only within 1 km of where it was last with you (after an
  Earth teleport, where you are).
- **Left-hand traffic (L2).** Tow roadside spots go to the curb side (the left in GB, JP, AU, IN, ZA...).
- **Unknown car trailers (L3).** The deck of a trailer without numbers (a modded one) is measured from its nodes.
- **Local food (L6).** The "Local and pub" menu has no Czech dishes any more.

- **Slow PCs and dropped connections.** The fallback also fills in while the helper has been searching or loading for
  90 s (a slow PC or connection), and uses what Earth already has while it fetches the rest (on a dropped connection the
  rest may never come). A wreck stays watched for its 3 s even through a stutter of several seconds. The road check
  waits 15 s after a teleport or a world move, and skips a route you are off (it is about to be planned again). The
  phone says "Cancel for free?" instead of "Cancel −0".
- **Hills (round 6).** The wall check behind a trailer or around a company vehicle now follows the ground's slope.
  On a hill, the flat ray hit the rising road behind a truck parked facing downhill and said "No room". The ground is
  sampled every 2 m, looking down from the ray's own height (so a carport roof is never taken for ground), and
  ground rising more than 0.6 m in one step counts as something in the way, not road.
- **Settings spacing (round 7).** Settings rows sat in plain wrapper blocks, so the list's spacing did not reach them and
  they touched. They now sit in a spaced stack, the dash position rows line up, and the two career buttons share a row.
  The layout test fails if rows are grouped in a plain wrapper again.
- **Narrow phone (round 7).** When the phone app is made narrower than its 290 px default, button words no longer break
  in the middle ("Compan / y contract"): a button that does not fit moves to its own line, and the Food / Freight / Taxi
  / Bus tabs shrink their text a little.
- **Text size (round 8, Jan asked).** Settings › Look › Text size: Small, Normal or Large (90 %, 100 %, 115 %). The
  phone, the dash phone and the Menu zoom their content and keep their size on screen. Kept with dark mode in
  settings/cargoEarth/ui.json, outside any career. The live map draws at the zoomed resolution so it stays sharp.
- **Round 9.** The wall check is measured from under the vehicle (a truck facing downhill has higher ground behind
  it), lets streets up to 35 % pass, and looks along a second ray 0.5 m up for low barriers between samples. A late Earth
  answer for a cell a newer ask covers is dropped, and an empty answer waits its retry time from when it came.
- **Dash phone shape (round 9, Jan asked).** The phone on the dash is now a rounded case with a rounded screen, like
  the phone app, instead of a flat block showing the phone's frame drawn inside it. The page on the dash draws no frame
  of its own; the mesh's rounded screen cuts the corners. About 170 triangles per phone, the same screen texture: no
  extra cost while driving.
- **Late Earth answers (round 6).** An Earth places answer that arrives after its ask timed out still fills its cell,
  but no longer cancels the newer ask, so two asks no longer run side by side.

Left as they are (deliberate exceptions to "native containers"): the invisible one-slot food bag for a car that fits
no parcel box (L4), and stock loads on your own trailers, which are part swaps (L5).

Untested in game.

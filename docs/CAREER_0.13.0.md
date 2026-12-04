# Cargo Earth 0.13.0

New cars at real dealerships, used cars at real sellers, breakdowns and crash repairs that work like a real car,
more wear (coolant, clutch, gearbox, engine, suspension, steering), trailers with their own breakdowns and dents,
and the delivery map on the real map.

**Update the mod and the helper.** The helper now finds car, truck and trailer dealers, so update both: run
`CargoEarthSetup.exe` (Windows) or `CargoEarthSetup-linux-x86_64` (Linux) and choose 1, or replace the mod with
`cargo_earth_career_0.13.0.zip` and the helper with `cargo_earth_helper_0.13.0.py`. Close BeamNG first. Keep only one
Cargo Earth ZIP installed. Saves are kept: each car keeps its share of every service interval. Requires
BeamNG.Earth 1.9.0-beta or newer.

**Not tested in game yet.** These changes passed the automated tests; please report what misbehaves. Details are in
`docs/DEALERS.md`, `docs/USED_CARS.md` and `docs/REPAIRS.md`.

## New cars
- **Real dealerships** sell new cars: 0 km, no wear, a full tank, at 2x the base price. Each real brand sells the
  BeamNG make modelled on it (Toyota -> Ibishu, BMW -> ETK, Renault -> Cherrier...). Car dealers sell cars, SUVs and
  vans; truck dealers sell vans, box trucks, tractors and trailers; trailer dealers sell trailers.
- **Garage › New cars** lists dealers within 40 km with a Route button. Buy on the lot, trade in or keep the old car.
- **Delivery** home or to the HQ for +10 %. **Factory order** is always on the list: every car and truck of every
  make, delivered at +10 %.

## Used cars at real sellers
- Each listing has a seller at a real address 1-15 km away. **Route** keeps the listing for you for an hour of play;
  the car waits by the road when you arrive. Buy within 150 m.
- **Look at it** works anywhere: the car stands in for yours, held still, with a Parts button to look it over.
- **Delivery** home or to the HQ for +15 %.

## Breakdowns and repairs
- **Realistic breakdowns.** Skipped tyres: one tyre goes flat. Skipped brakes: one brake fails and the car pulls.
  Old oil: the engine runs hot, stalls, wears its piston rings, then knocks, then seizes. Old coolant: a radiator
  leak, then a blown head gasket. Ignored, more wheels go, up to all of them.
- **More wear:** coolant, clutch, gearbox, engine overhaul, suspension (soft, bouncing) and steering (slow, pulls).
  Shorter intervals, low prices; trucks go longer between services. Used cars come part way through each interval.
- **What's wrong** (Garage › My car) lists wear and crash damage together. Fixes: fit the spare tyre, top up oil
  after a crash leak, roadside help, patch up (only what the car needs to drive), full repair, or a tow to a repair
  shop, fuel station, home or HQ. Every fix takes play time.
- **Where:** small jobs (tyres, brakes, leaks) at fuel stations, big jobs (engine, gearbox, body) at repair shops,
  home or HQ. Shop jobs take 1-3 hours of play.
- A breakdown card shows on every phone screen. Passengers take a star off for a badly dented car.
- **Trailers like cars:** flat tyres and failed brakes on the trailer, dents kept, roadside help, repairs and tow.
- A new engine or gearbox from the Parts shop is as new; the old one keeps its wear as a spare.

## Other changes
- **Shorter texts** across the phone, Menu, HQ and notices: short labels and one fact per notice.
- **Delivery map** on the real OSM map (the simple map stays when chosen or without the helper).
- **Moving home** costs about half an hour of pay and then waits two hours of play (the first home is free).
- **Settings:** brightness for the phone and the dash phone, phone sounds, speeding chime, moving effects, 12-hour
  clock.

## Fixes
- The tank level is kept when a save loads.
- Parts shop: wheels no longer come off when the saved damage goes back on.
- From the release review: saves from 0.12.3 keep their service wear; an engine overhaul mends the engine in the
  game too; trailers are billed only for the wheels they have; no dent star before the car was checked; a failed
  pause keeps the used car you look at; a failed oil top-up is always refunded.

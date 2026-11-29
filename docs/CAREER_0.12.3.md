# Cargo Earth 0.12.3

Hotfix release with own trailers for freight, trailers behind cars, vans and box trucks, and fixes for loading a save (burst tyres,
damage put back on ground that was still loading) and for a drop-off that would not count.

**Update the mod.** The helper only changes its version number, so 0.12.x helpers keep working; the installer updates
both anyway. Run `CargoEarthSetup.exe` (Windows) or `CargoEarthSetup-linux-x86_64` (Linux) and choose 1, or replace
the mod with `cargo_earth_career_0.12.3.zip`. Close BeamNG first. Keep only one Cargo Earth ZIP installed. Saves are
kept; trailers the firm owned move to your trailers at the headquarters. Requires BeamNG.Earth 1.9.0-beta or newer.

**Not tested in game yet.** These changes passed the automated tests; please report what misbehaves. Details of the
trailer rules are in `docs/CAREER_OWN_TRAILERS.md`.

## Own trailers
- **Your trailers** in Garage → Trailers: box trailers (28/48/53 ft), insulated box (reefer), flatbeds (32/48/53 ft),
  fuel and food tankers, log trailer, container chassis (20/40 ft), car trailers, tilt decks, utility and enclosed
  cargo trailers, and drawbar trailers for box trucks. Buy them new, or used at real yards near you (40–95 % of the
  new price, with km, wear and damage).
- **Trailer spots.** Home steps give 1 / 2 / 3 / 5 spots, the new Trailer yard room (1,500) adds 2, the headquarters
  holds 6. Take a trailer out, park it, hitch it again, or have one you left somewhere brought home for a fee.
- **Jobs follow the trailer on your hitch.** A tanker gets fuel, chemicals, LPG, milk (food tanker) and fuel station
  resupply; a box trailer parcels or dry bulk; the reefer chilled food; flatbeds, log trailers and container chassis
  carry BeamNG's own loads (coils, pipes, planks, marble, logs, hay, containers), swapped on at the pickup and off at
  the drop. No trailer on the hitch: the phone says why there are no tractor jobs (tow jobs still come).
- **Choose the amount** (− / + / Full) on the offer and at the pickup. Pay = a fixed part plus a distance part that
  grows with how full you load. **Fill up the rest**: a box load with room left can take up to two extra
  consignments to stops on the way.
- **Trailers behind a car, SUV, van or box truck**: tilt deck hay and planks, and **home deliveries** (a sofa,
  armchairs or planks from a store to an address 1.5–8 km away) with a utility or enclosed trailer. Hauls behind a
  trailer count toward the van and box truck unlocks.
- **Upkeep like cars**: tyres and brakes wear, overdue service can break a trailer down, crash damage becomes a repair
  bill (at most half its value), repaired at home or the headquarters.
- **Hired drivers** take your best-paying free trailer parked at home or the headquarters and are paid by its family;
  a box truck driver with a drawbar trailer earns 1.45 times as much. The firm no longer sells trailers, and the
  +12 % firm trailer bonus is gone.
- Company contracts still lend you the company's tractor and trailer.

## Fixes
- **Burst tyres after loading a save.** The saved car is raised until no wheel is below the ground, so it drops onto
  its wheels instead of a tyre landing inside uneven ground. Saved damage now goes back on only once BeamNG.Earth has
  loaded the ground under the car and the car stands still (at most 30 s).
- **A drop-off that would not count** (2 m from the stop, the phone still said Straight line): the stop's level check
  only refuses a car when that level really exists where the car is.
- **Taxi offers** show the pickup distance rounded.
- **No more cars for 0.** A cheap worn listing or a mod car with a placeholder value could be priced at 0 CZK. Every
  car now costs at least 250, mod configs valued under 100 are not sold, and saved listings at 0 are lifted.

## Dash phone
- **Side buttons follow the screen.** The six buttons beside the dash phone do what fits the page shown (Accept and
  Decline on an order, Play and next station on Radio, zoom and routes on Map, Close in the Menu). Each button's label
  in the cabin says what it does now; a button with nothing to do has no label. Four buttons below the phone switch
  tabs: Work, Map, Radio and Menu.
- **Optional keys** in Controls > Gameplay (no keys set by default): go online, accept, decline, route, next page,
  radio, Menu, fold, and the six phone buttons. Everything still works by clicking.
- **Touch grid out of sight.** The game used to draw every click box near where you aim, so the whole grid showed over
  the phone. Now only the box you aim at shows. The boxes are measured against the screen the first time you aim in a
  car and moved onto it if the game put them off (the car reloads once). No scroll bars on the dash screen.

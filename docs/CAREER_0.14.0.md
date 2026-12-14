# Cargo Earth 0.14.0

Long taxi rides to far towns, an optional landscape phone (floating and dash), one Switch save button, and fixes
for the dash phone, truck classes and the road ETA.

**Update the mod and the helper.** Run `CargoEarthSetup.exe` (Windows) or `CargoEarthSetup-linux-x86_64` (Linux)
and choose 1, or replace the mod with `cargo_earth_career_0.14.0.zip` and the helper with
`cargo_earth_helper_0.14.0.py`. Close BeamNG first. Keep only one Cargo Earth ZIP installed. Saves are kept.
Requires BeamNG.Earth 1.9.0-beta or newer.

## New
- **Long taxi rides.** Set the taxi's longest ride over 25 km in Settings and rides go to the bus or railway
  station of real towns in that ring (or the town centre where no station is mapped). Long rides pay the full
  13 CZK per km. Defaults are unchanged; the limits now reach 800 km for taxis and 20 km for food and groceries.
- **More towns.** Long hauls, coaches and far taxi rides now pick from 108,878 towns of 2,000+ people worldwide
  (Czechia: 616 instead of 12), mixing sizes so big cities come more often but small towns still appear.
- **Destination precache.** On taking a job over 25 km away, the helper loads the places around its destination
  ahead of time (needs the new helper).
- **Landscape phone (optional).** Settings › Look › Phone shape: Portrait | Landscape. Work and Radio show as two
  halves side by side. A phone resized by hand in the UI Apps editor goes landscape too when it is wide.
- **Landscape dash phone (optional).** Settings › VR › Dash phone shape: Portrait | Landscape (19 × 10 cm).
- **One Switch save button** in Settings, in a career and in free play. The small "Free play · Career" button on
  the Work screen is gone.

## Fixes
- **Whole-route map** no longer zooms out too far on a short or wide phone.
- **Road ETA** on the phone shows minutes (131 s showed as "2 h 11 min").
- **Dash phone** is no longer stuck on "Putting it on this car's dash..." in cars other than the career car; when a
  car won't take the phone it says so and the support report shows why.
- **Truck classes:** any truck body style (Expedition, Dump, Flatbed, Tanker, Mixer...) or a vehicle of 5.5 t+ is a
  rigid truck; fifth-wheel trucks are tractors; ambulances are vans; tiny hot-rod vans are cars. Used-car listings
  use the same rules.
- **Radio stops** when you leave the map for the main menu.

## Not tested in game yet
These passed the automated tests. Please check:
- [ ] Taxi with longest ride over 25 km: a far town's station is offered, the ride finishes and pays
- [ ] Long haul / coach to a small town
- [ ] Phone shape Landscape: the phone box turns and both halves work; back to Portrait
- [ ] Dash phone Landscape: mesh, click grid and side buttons line up
- [ ] Whole-route map fit on the phone
- [ ] Dash phone in a car that isn't your career car
- [ ] Switch save from a career and from free play
- [ ] Radio stops on leaving to the main menu
- [ ] A modded or stock heavy truck shows as Rigid truck and gets freight

# Cargo Earth 0.13.1

A hotfix for 0.13.0: saves that failed, a phone that could freeze, a repair screen that stayed black, refuelling
that crashed, plus the new picture grid for new and used cars.

**Update the mod and the helper.** Run `CargoEarthSetup.exe` (Windows) or `CargoEarthSetup-linux-x86_64` (Linux)
and choose 1, or replace the mod with `cargo_earth_career_0.13.1.zip` and the helper with
`cargo_earth_helper_0.13.1.py`. Close BeamNG first. Keep only one Cargo Earth ZIP installed. Saves are kept.
Requires BeamNG.Earth 1.9.0-beta or newer.

## Fixes
- **Saves no longer fail** during home deliveries with your own trailer and during drawbar jobs ("Save failed.
  Retrying…" for the whole job in 0.13.0).
- **The phone, its map, OSM tiles, buttons, Route, the Menu button and the radio no longer freeze** after a Lua
  error. A call with no answer is given up after 4 s; the error goes into the support report.
- **Repair fade:** the black screen always comes back after a repair.
- **Towing** to a place no longer fades to black over BeamNG.Earth's loading.
- **Game pumps:** a car whose fuel module is missing gets it registered again instead of a Lua crash; a car that
  never answers shows "Refuel failed" after 4 s.
- **The mod waits for your choice.** Until you pick Career or Free play it doesn't touch your cars (no dash phone,
  pump hook, signs, cameras or offers). Free play players start straight away next time.
- **Freight loading** says when the cargo boxes never answer instead of "Loading freight…" for ever.
- **Career list** rebuilds from every career file if `saves.json` is lost.
- **Helper** answers with the reason when a request fails, and the game shows it.
- Smaller: bus/coach loaner keeps its config, a paid order always ends, leftover damage files are cleaned, a
  trailer that vanished goes home instead of to 0°, 0°.

## Garage
- **New and used cars as a picture grid.** Tap a car for its card with the big picture, specs and buttons. Chips for
  kind, brand and order (Cheapest, Dearest, A–Z). Trailers come after the cars or on their own **Trailers** chip.
- **Debt warning:** a red card with **Pay debt** (opens Finances). Buying is disabled while in debt.
- **Bigger Menu window** (94 % × 92 % of the screen). Car names are no longer doubled.

## Not tested in game yet
These passed the automated tests. Please check:
- [ ] Choose Career / Free play at first start: nothing happens to the car before the choice
- [ ] Each repair type fades back in
- [ ] Tow to a place while Earth is still loading
- [ ] Home delivery with your own trailer and a drawbar job save without "Save failed"
- [ ] Phone, live map and OSM tiles keep updating through a long drive
- [ ] Radio play and stop
- [ ] Refuel at a game pump, in career and in Free play
- [ ] New/Used cars grid: open a card, Buy, Route, Look at it, Deliver
- [ ] Debt card Pay debt opens Finances
- [ ] Menu window size on your screen

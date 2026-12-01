# Breakdowns, crashes and repairs (issue #241, part A)

Decided with Jan on 2026-12-01. Part B (repairs only at the right places, a tow chooser, body damage on passenger
jobs) comes later.

## What's wrong

Menu › Garage › My car has one **What's wrong** card for wear and crashes. Each row says its cause:

- **Wear** – the mod's own breakdowns after skipped service (`cargoEarth/upkeep`): a worn tyre gone flat, a worn
  brake, old oil.
- **Crash** – what the game itself flags after a hit, read from the car (`vehicleState.report`):
  - flat tyres, broken wheels and brakes (per wheel);
  - the engine's damage flags (radiator or oil pan leak, head gasket, seized engine…);
  - broken drivetrain parts;
  - parts that need replacing (BeamNG `partCondition`, like the stock career).

A flat from wear and a flat from a crash look the same in the car. The list tells them apart (the wear breakdown
knows its wheel), and every fix works on both.

## Fixes

Every fix takes play time. The game fades the screen (`ui_fadeScreen`), the phone shows what happened, and the
career clock jumps forward, so order timers keep running and an order can still be late or fail.

| Fix | Time | Price | Notes |
| --- | --- | --- | --- |
| Fit spare tyre | 10 min | free, then a new spare at a station (a quarter of a tyre service) | Only cars whose parts include a real spare tyre (e.g. `pigeon_sparetire`; not the water ballast). One flat tyre. |
| Top up the oil | 5 min | 40 CZK | Only for crash oil leaks. Old oil needs an oil change, not more oil. It keeps leaking. |
| Roadside help | 30 min | as before (2 services + fee) | Wear breakdowns. Insured car: one free call per 60 min of play. |
| Roadside tyre | 30 min | a quarter tyre × 2 + fee per flat | Crash flats when no spare can be fitted. Same free call. |
| Make it drivable | 15 min + 10 per problem (max 90) | drivable share of the crash bill | Mends what the car needs to go, stop and steer. The body keeps its damage and the rest of the bill. |
| Full repair | 20 min + 8 per part + body work (max 150) | the whole bill | As before (insurance, "Pay it all yourself"). |

The crash bill is still the game's damage number (capped at half the car's value). Its drivable share is the drivable
parts' share of the damaged parts' shop value. It is never less than the flagged problems' own prices, since a crash
puncture adds no damage number.

## How the car is mended in part

The game can only repair the whole car. So the car's damage is saved first, the car repaired, and the saved damage
put back on every part except the mended ones (`vehicleState.partialLoad` with `cargoEarthSkip`, the same partial
load the parts shop uses). A new snapshot is taken afterwards.

Drive parts are found by words in the part name (`repairs.DRIVE_WORDS`: engine, radiator, wheel, tyre, brake,
suspension, steering…).

## Untested in game

Check these in game:

- the car-side report (`partCondition.getConditions`, damage tracker names);
- the partial restore leaving the drive parts new;
- the oil top-up (it finds the engine's oil level among the thermals module's upvalues);
- the fade.

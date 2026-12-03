# Breakdowns, crashes and repairs (issue #241, part A)

Decided with Jan on 2026-12-01. Part B (below): repairs only at the right places, a tow chooser, body damage on
passenger jobs.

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
| Top up oil | 5 min | 40 CZK | Only for crash oil leaks. Old oil needs an oil change, not more oil. It keeps leaking. |
| Roadside help | 30 min | as before (2 services + fee) | Wear breakdowns. Insured car: one free call per 60 min of play. |
| New tyre (roadside) | 30 min | a quarter tyre × 2 + fee per flat | Crash flats when no spare can be fitted. Same free call. |
| Patch up | 15 min + 10 per problem (max 90) | drivable share of the crash bill | Mends what the car needs to go, stop and steer. The body keeps its damage and the rest of the bill. |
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

## Where repairs happen (part B)

| Job | Where |
| --- | --- |
| Small: tyres, wheels, brakes, radiator, oil leaks, exhaust | fuel station, repair shop, home, HQ |
| Big: engine, drivetrain, suspension, steering, body | repair shop, home, HQ |

Patch up needs the place for its drive rows; Full repair for all rows (any body work makes it big). Roadside fixes
(spare, top-up, roadside help) work anywhere. Repair shops are the helper's `garage` places (`S.autoIdx`), 150 m.

## Tow

Garage › My car › Tow lists the 3 nearest places that can do the repair (shops only for a big job, shops and fuel
stations for a small one, up to 60 km), then home and HQ, always. Price: 200 CZK + 20 CZK per road km (straight
km × 1.3). An insured car's free roadside call (once per 60 min of play) covers the first 40 km; past that, 20 CZK per
km. Time: 20 min + the drive at 50 km/h (max 4 h). The insured write-off tow home/HQ stays free as before.

## Body damage

Selling or trading in already takes the unpaid bill off the car's value. Passenger jobs (taxi, bus, coach) lose one
star while 400 CZK or more of body work is left (crash damage since you bought the car; wear and age don't count).
Deliveries never care.

## Trailers (2026-12-03)

Your own trailers now break down and get repaired like cars (Jan picked this on 2026-12-03):

- **Breakdowns happen on the trailer.** Skipped tyre or brake service gives a flat tyre or a failed brake on one
  trailer wheel (`gamecar.breakdownApply` with the trailer's vehicle id). Before, the money was just taken. It stays
  broken until it's fixed, and a reset doesn't fix it.
- **Fixes.** *Roadside help* (the phone's Trailer card, Garage › My car, or Garage › Trailers) costs the same as a
  car's and takes 30 min. A service of that item at a fuel station also fixes it. A brake gets its torque back. For a
  new tyre, the trailer is repaired in place and its dents put back on, except for the tyres.
- **Dents are kept.** A few seconds after new damage, the trailer's shape is saved (`damage.captureTrailer`, on its
  pool row, in its own file beside the save like a car's). When the trailer is taken out again, reset or towed, the
  dents go back on once it's on the hitch (`rigs.settle`).
- **Body repair is big work.** It can be done on your hitch at a repair shop, home or HQ (time passes:
  20 min + 1 min per 60 CZK, at most 2 h), or parked at home or HQ, as before. The real trailer is repaired and its
  saved dents dropped.
- **What's wrong** lists the hitched trailer's rows (*Trailer tyre flat*, *Trailer brake failed*, *Trailer body*),
  with *Trailer roadside* and *Repair trailer* buttons.
- **Tow.** Your own empty trailer comes along: +50 % of the paid tow (the free call never covers the trailer). It's
  stored at the place and put back on the hitch there. A job's or the company's trailer must still be unhitched first.

## More car wear (2026-12-03)

Jan picked more wear: coolant, clutch, gearbox and engine. No random faults (Jan). Prices were first cut so the
average upkeep cost per km stayed at 0.304 CZK/km. Then Jan set every interval to 1/4 of a real car's (the world and
the cars' mileage are real), keeping the low prices. Services still came too rarely to matter, so Jan cut every interval to a quarter again (1/16 of
a real car's), then made each a quarter longer, with the same prices: upkeep is now about 0.35 CZK/km with shocks and
steering (`upkeep.costPerKm`).
A car saved under the longer intervals keeps its share of each (`upkeep.SERVICE_SCALE`): half way to an oil change
stays half way, so nothing comes due all at once.

| Item | Every (real) | Price (car) | Breakdown | Where |
| --- | --- | --- | --- | --- |
| Oil change | 1,175 km (15,000) | 45 | hot engine, stalls, seizes | station, shop, home, HQ |
| Tyres | 3,905 km (50,000) | 225 | one tyre bursts | station, shop, home, HQ |
| Brakes | 3,125 km (40,000) | 125 | one brake fails | station, shop, home, HQ |
| Coolant | 9,375 km (120,000) | 45 | overheating, low power | station, shop, home, HQ |
| Clutch | 11,720 km (150,000) | 445 | slips (90 min job) | shop, home, HQ |
| Gearbox | 6,250 km (80,000) | 445 | drags (2 h job) | shop, home, HQ |
| Engine overhaul | 19,530 km (250,000) | 665 | low power, misfires (3 h job) | shop, home, HQ |
| Suspension | 7,815 km (100,000) | 335 | shocks soften, it bounces (2 h job) | shop, home, HQ |
| Steering | 9,375 km (120,000) | 225 | slower steering, pulls to one side (1 h job) | shop, home, HQ |

- Trucks go longer between services (`upkeep.TIER_EVERY`): van x1.3, box truck x2.5, semi x3 (trailers: medium
  x2.5, large x3). Their services cost more each (`TIER_COST`), so per km they cost about what a car does.
- A used car's parts were serviced now and then over its life (`upkeep.usedShare`): each item sits somewhere in its
  own interval, never past 60 % of it, and never past the car's odometer. A worse car tends to be further along, and the
  same car always gets the same numbers. The listing's own faults (oil, tyres or brakes overdue) are in the ad and come
  on top.
- Engine damage uses the game's own failures, step by step (Jan), on top of what each breakdown did before:
  - old oil: hot, rough and stalling, plus worn piston rings (80 % torque, burns oil); the next breakdown roll makes the
    rod bearings knock, the one after seizes it;
  - old coolant: overheating and low power, plus a leaking radiator (the game's radiator condition: some coolant gone,
    a slow leak); the next roll blows the head gasket (coolant pours out, it overheats fast);
  - engine overhaul overdue: the piston rings wear; the worn-out engine's breakdown, driven on, seizes it (a tow to a
    workshop, whose overhaul mends it);
  - gearbox worn out, driven on: it breaks (the game's own gearbox part at no integrity, so it will not drive; a tow).
- Worn tyres and brakes: each wheel has its own chance (`upkeep.itemChance`, by how far that item is overdue), so
  ignored, more go, up to every wheel it has (`upkeep.maxWheels`: its own count from the car report, else 4 for a car or
  van, 6 for a box truck, 10 for a semi, 2/4/6 for small/medium/large trailers). Each extra wheel adds a service to the
  roadside bill (a truck's wheels share it: 4/wheels of a service each). Trailers too.
  Rings, knock and gasket are set by name through the engine's thermals (a plain integrity number blows them all) and
  make the overhaul due. A coolant service mends the leak; the rest stays until the overhaul or a new engine
  (`car.engineDamage`, carried with a spare engine). Applied again after a reset.
- Shocks and steering (`gamecar.applyChassis`): the dampers (found like the game's partCondition finds them) lose
  damping down to 60 % when due, 30 % after the breakdown; the steering racks move slower (75 %, 50 %), and a steering
  breakdown sets the wheels 6 % of lock off centre so the car pulls. Put back after every reset. Electric cars have
  them too; trailers don't.

- A new engine or gearbox bought in the Parts shop is as new (engine: engine, oil, coolant; gearbox: gearbox, clutch)
  and clears that breakdown. It never costs less than 1.5x its rebuild (`upkeep.newPartFloors`: engine 1,000, gearbox
  1,335 CZK for a car), so it is no cheap way round an overhaul. The part taken off keeps its wear as a spare
  (`garage.spareWear`), and fitting it again brings that wear back.
- The clutch, gearbox and engine weaken in the car from 70 % of their interval, down to *worn* when due. This uses
  the game's own part condition (`upkeep.nativeWear` → `faults.native` → `gamecar.applyCondition`). It's applied again
  whenever the wear moves a step (0.05). The clutch is now its own device group (`FAULT` clutch), separate from the gearbox.
- Their breakdown needs a repair shop, home or HQ (Garage › Service there). Roadside help can't fix it. The car
  still drives, slowly. The phone card offers Tow instead of Roadside help.
- Repair shops now count as a service spot for every item.
- Hard launches don't add wear. The game's own clutch heat already punishes them.
- Electric cars: tyres and brakes only.

## Untested in game

Check these in game:

- the car-side report (`partCondition.getConditions`, damage tracker names);
- the partial restore leaving the drive parts new;
- the oil top-up (it finds the engine's oil level among the thermals module's upvalues);
- the fade.

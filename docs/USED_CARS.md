# Used cars at real sellers

Jan (2026-12-03): used cars work like the new ones. Code: `cargoEarth/usedsale.lua` (pure) and `cargoEarth/usedshow.lua`
(the car by the road), wired in core (`garageDealer`, `garageBuyListing`, `garagePreview`, `usedRoute`, `usedDeliver`,
`usedSellerTick`).

- **Seller:** each listing gets a real address (the courier's address rows) 1-15 km from you. When you've moved more
  than 30 km away (or teleported), it gets a new one, unless you set the route to it.
- **Route to the seller:** sets the GPS and keeps the listing for you for 60 min of play, even past its expiry. A ring
  marks the seller.
- **Spawned early (Jan: spawning lags the game):** only a seller you routed to gets a car. It's spawned hidden 500 m
  above you the moment you press Route, and its physics are turned off after 2 s.
- **On the spot:** within 300 m (and within 120 m or slow), the hidden car is moved to the road at the address, the way
  a tow job's car is:
  - It goes only on a streamed road's curb, on ground near the road's height with headroom (not in or on a building).
  - No other vehicle can be there, you included. Up to 7 places along the road are tried.
  - The ground must stay the same for 1 s.
  - It's watched for 3 s after it is put down.
  - Beyond 1.5 km (driving off or teleporting) it goes back up out of sight. It's taken away when the hold ends, when the listing is gone, when you route to another seller, or while you look at it.
- **Buy** works only within 150 m of the seller. **Look at it** works anywhere (Jan): the car replaces yours where you stand, held still (no driving, Jan), with a Parts button that opens the game's parts window to look at it. Changed parts are put back when the window closes, and it can't be bought until then. A car you are looking at is bought only at the seller. Buying turns your car into it (Jan chose A), then it's
  moved to where the car stood.
  - **Keep my current car:** the old one goes home (My cars). It's greyed out when no spot is free; then you trade it in.
  - The same Keep rule now applies at new-car dealers.
- **Delivery:** home or HQ at +15 %, with no other fee. It waits in My cars with its km, condition and faults. Its
  missing parts are worked out when you first drive it.
- **No addresses known** (no helper data): a listing has no seller and is delivered only (Jan, 2026-12-03); it gets a seller once addresses arrive.

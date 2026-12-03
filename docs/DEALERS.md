# New-car dealerships

Real car and truck dealerships sell new cars: 0 km, no wear, no faults, a full tank.

- **Places:** Overture places the helper already streams as car places. A `car_dealer` (not `used_car_dealer`) or
  `truck_dealer` / `commercial_vehicle_dealer` row keeps kind `g` (it still repairs cars) and gets two more fields:
  `"car" | "truck"` and the Overture brand. Old mods read only the first six fields. The Earth places fallback flags
  dealers the same way (no brand there, the name is used). Area cache version 9.
- **Makes:** the dealer's brand or name picks the BeamNG makes by the real brand's home country
  (`cargoEarth/dealers.ORIGINS`): Japanese, Korean and Chinese brands sell Ibishu and Hirochi; German, Czech and Swedish
  brands sell ETK; French brands sell Cherrier; Italian brands sell Autobello and Civetta; American brands sell Gavril,
  Bruckell, Soliad and Burnside. No known brand, or none of its makes installed: every make. Car dealers sell cars,
  SUVs and vans; truck dealers sell vans, box trucks and tractors. Up to 3 configs per model (cheapest, middle,
  dearest), 30 at most.
- **Price:** `NEW_MARKUP` 2 x the base price (the firm's factory price; Jan's pick: used prices unchanged, a used car
  with 100 000 km is about 0.63 x and with 200 000 km about 0.5 x, so new is about 3-4 x those).
- **Buying:** Garage > New cars lists dealers within 40 km, the picked one's stock and a Route button. Buy only on
  the lot (150 m; a blue ring of 60 m shows the lot when you are within 400 m). Trade-in or keep the old car, as with used cars.

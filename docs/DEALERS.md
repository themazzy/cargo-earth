# New-car dealerships

Real car and truck dealerships sell new cars: 0 km, no wear, no faults, a full tank.

- **Places:** Overture places the helper already streams as car places. A `car_dealer` (not `used_car_dealer`) or
  `truck_dealer` / `commercial_vehicle_dealer` row keeps kind `g` (it still repairs cars) and gets two more fields:
  `"car" | "truck"` and the Overture brand. Old mods read only the first six fields. The Earth places fallback flags
  dealers the same way (no brand there, the name is used). Area cache version 9.
- **Makes:** each real brand maps to the BeamNG make modelled on it (`cargoEarth/dealers.ORIGINS`, Jan: all major
  makers): Toyota, Honda, Suzuki -> Ibishu; Nissan, Mitsubishi, Subaru, Mazda -> Hirochi; GM -> Gavril; Ford ->
  Gavril, Soliad, Burnside; Chrysler, Dodge, Jeep -> Bruckell; BMW, Mercedes, Audi, Porsche, Volvo, JLR -> ETK;
  VW group, Opel -> ETK and Cherrier; Renault, Peugeot, Citroën, Dacia -> Cherrier; Fiat, Lancia, Alfa -> Autobello;
  Ferrari, Lamborghini, Maserati, McLaren, Aston Martin -> Civetta; Korean, Chinese, Indian, Russian -> Ibishu and
  Hirochi. No known brand, or none of its makes installed: every make. Car dealers sell cars, SUVs and vans; truck
  dealers sell vans, box trucks and tractors. Up to 3 configs per model (cheapest, middle, dearest), 30 at most.
- **Price:** `NEW_MARKUP` 2 x the base price (the firm's factory price; Jan's pick: used prices unchanged, a used car
  with 100 000 km is about 0.63 x and with 200 000 km about 0.5 x, so new is about 3-4 x those).
- **Buying:** Garage > New cars lists dealers within 40 km, the picked one's stock and a Route button. Buy only on
  the lot (150 m; a blue ring of 60 m shows the lot when you are within 400 m). Trade-in or keep the old car, as with used cars.
- **Delivery:** from any dealer's page, a new car can be delivered home or to HQ (where you have one) for
  a flat +10 % on the price (`DELIVERY_MARKUP`, Jan: no distance fee). A factory order is already +10 %, so it is
  delivered at its listed price. It waits in My cars there; it needs a free spot.
- **Which dealers are listed (2026-12-03 check of 12 places in CZ, DE, USA, RU, IN, CN, JP, DK):** Overture files
  used-car lots, parts shops and rentals as car dealers too; 50-80 % have no brand. So only branded car dealers and
  truck dealers are listed, unless there is none within 40 km. Brand names in Japanese, Russian and Chinese count.
  With that, every place had a dealer within 4.2 km and 3-6 of the 6 make groups within 20 km.
- **Factory orders (Jan):** a branded dealer also lists every other installed make as a factory order (the cheapest
  config of each model) at `ORDER_MARKUP` 1.10 x its new price, bought on the lot or delivered like the rest, so every
  make is reachable everywhere.
- **Trailers (Jan):** truck dealers and Overture `trailer_dealer` places (a third dealer kind, `"trailer"`) list the new
  trailers of Garage > Trailers at the same prices, delivered home or to the HQ yard. Trailer dealers sell no cars.

## Factory orders from anywhere

Jan (2026-12-03): with delivery, a dealer nearby is not needed. The dealer list always ends with **Factory order**
(`dealers.FACTORY`, id `factory`). It sells every car, SUV, van, box truck and tractor of every make, with up to three
configs per model, at the new price +10 % (`ORDER_MARKUP`). It's delivered only, to home or the HQ, at that price
with no other fee. New trailers are shown there too. When no dealer is near, the
page opens on the factory.

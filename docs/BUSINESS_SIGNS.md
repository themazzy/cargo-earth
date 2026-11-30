# Business signs

Every business the mod knows gets a sign with its real name and a small icon for what it is, on the building
BeamNG.Earth generated for it. Only places near the player have signs, and Menu → Settings → **Business signs** turns
them off (they are on by default; the choice is kept like the speed cameras').

## Which places

The places the mod already has for its jobs, nothing more is downloaded for the signs:

| Places | Board | Icon |
|---|---|---|
| Restaurants (pizza, burgers, Asian, kebab, café, pub, other) | brick red (café brown, pub wine) | pizza slice, burger, bowl, skewer, cup, beer mug, fork and knife |
| Grocers | green | trolley |
| Workplaces: shops / logistics, yards, ports / factories and works | green / blue / slate | trolley / warehouse / factory |
| Filling stations, chargers | amber, teal | pump, bolt |
| Car parts shops, repair workshops | grey | spanner |

## Where the sign goes

1. For each place within 250 m, the mod asks BeamNG.Earth once for the building footprints round it (modding API 1.4
   `buildings`, BeamNG.Earth 1.10 and newer). They are kept in lat / lon, so a rebase or teleport does not ask again.
2. The place belongs to the building it stands in, or the nearest one within 12 m.
3. The sign goes on that building's wall facing the nearest road, 3.15 m (or 2.55 m) above the ground in front of
   it, after rays confirm a flat stretch of the wall Earth loaded. Several businesses in one building get their own
   stretch of wall each.
4. A place standing in no building (a filling station's forecourt, a yard) gets a two-sided sign on two posts, its
   face to the road and at least 2.5 m off the carriageway.
5. A wall that is not loaded yet is tried again every 4 s, at most 8 times.

Signs go away past 330 m, at most 30 are up at once, and each is a separate small mesh without collision written to
the user folder's `temp/cargoEarthSigns` (deleted again when the sign goes). Without BeamNG.Earth's building data
every sign stands on posts.

## Lettering

Letters are flat rectangles (no textures), built by `tools/make-sign-font.py` from Roboto Condensed Bold into
`cargoEarth/signglyphs.lua`: Latin with all European accents, Greek and Cyrillic. A name with too few of those
letters (Chinese, Arabic, ...) shows what the place is instead ("Restaurant", "Fuel"). Names longer than 32
characters end in "…".

## Credit

The mesh writing and the wall search follow the MIT-licensed
[BeamNG.Earth Business Signs](https://github.com/wyo-backroads/Beamngearth-Business-Signs) add-on
(© 2026 wyo-backroads, TecnaGamer). That add-on puts signs with made-up names on every shop of Earth's places; with
both installed, a restaurant can have two signs.

## Not checked in the game yet

- the signs' look (materials, size, light) and that the meshes load from `temp`
- the wall search against Earth's real building collision, and the posts' height on slopes
- frame time with 30 signs up while driving through a town

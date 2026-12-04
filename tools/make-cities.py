"""Build mod data/cities.json: the towns long jobs go to (taxi rides past 25 km, coaches, long-haul freight).

Overture Maps divisions (localities with a population of MIN_POP or more, ODbL via OpenStreetMap), plus the Natural
Earth 1:10m populated places (public domain) the file held before, for countries where OSM has few population tags.
A Natural Earth town within MERGE_KM of an Overture one is the same town and is left out.

    python tools/make-cities.py [--release 2026-10-21.0]

Needs pyarrow and fsspec (reads only the needed columns over HTTPS, about 1 minute).
"""
import argparse
import json
import math
import os

import fsspec
import pyarrow.compute as pc
import pyarrow.parquet as pq

MIN_POP = 5000
MERGE_KM = 5
BUCKET = "https://overturemaps-us-west-2.s3.us-west-2.amazonaws.com"
OUT = os.path.join(os.path.dirname(__file__), "..", "mod", "cargo_earth", "lua", "ge", "extensions", "cargoEarth",
                   "data", "cities.json")


def km(a, b):
    x = math.radians(b[1] - a[1]) * math.cos(math.radians((a[0] + b[0]) / 2))
    y = math.radians(b[0] - a[0])
    return math.hypot(x, y) * 6371


def overture(release):
    fs = fsspec.filesystem("https")
    prefix = f"release/{release}/theme=divisions/type=division/"
    listing = fs.cat(f"{BUCKET}/?list-type=2&prefix={prefix}").decode()
    keys = [k.split("</Key>")[0] for k in listing.split("<Key>")[1:]]
    rows = []
    for key in keys:
        with fs.open(f"{BUCKET}/{key}", block_size=8 << 20) as f:
            pf = pq.ParquetFile(f)
            for i in range(pf.num_row_groups):
                tb = pf.read_row_group(i, columns=["names", "country", "subtype", "population", "bbox"])
                tb = tb.filter(pc.and_(pc.equal(tb["subtype"], "locality"),
                                       pc.greater_equal(tb["population"], MIN_POP)))
                for r in tb.to_pylist():
                    name, b = (r["names"] or {}).get("primary") or "", r["bbox"]
                    if name and r["country"]:
                        rows.append([name, r["country"], round((b["ymin"] + b["ymax"]) / 2, 4),
                                     round((b["xmin"] + b["xmax"]) / 2, 4), round(r["population"] / 1000, 1)])
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", default="2026-10-21.0")
    a = ap.parse_args()
    with open(OUT, encoding="utf-8") as f:
        old = json.load(f)
    # the Natural Earth towns: the whole old file, or the rows marked "ne" once this script has run
    if str(old.get("source", "")).startswith("Natural Earth"):
        natural = old["rows"]
    else:
        natural = [r for r in old["rows"] if len(r) > 5 and r[5] == "ne"]
    rows = overture(a.release)
    grid = {}
    for r in rows:
        grid.setdefault((int(r[2] // 0.1), int(r[3] // 0.1)), []).append(r)
    for r in natural:
        cell = (int(r[2] // 0.1), int(r[3] // 0.1))
        near = [o for dr in (-1, 0, 1) for dc in (-1, 0, 1) for o in grid.get((cell[0] + dr, cell[1] + dc), [])]
        if not any(km(r[2:4], o[2:4]) <= MERGE_KM for o in near):
            rows.append([r[0], r[1], r[2], r[3], r[4], "ne"])
    rows.sort(key=lambda r: (r[1], -r[4], r[0]))
    out = {"source": f"Overture Maps {a.release} divisions, localities of {MIN_POP}+ people (ODbL, OpenStreetMap "
                     "contributors), plus Natural Earth 1:10m populated places of 30,000+ (public domain, rows marked "
                     "\"ne\"); [name, iso2, lat, lon, population/1000(, \"ne\")]",
           "rows": rows}
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(len(rows), "towns,", os.path.getsize(OUT) // 1024, "KB")


if __name__ == "__main__":
    main()

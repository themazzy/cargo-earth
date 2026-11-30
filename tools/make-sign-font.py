#!/usr/bin/env python3
"""Build the business signs' lettering and icons as rectangles (cargoEarth/signglyphs.lua).

Signs are plain meshes with one colour per material, so every letter is a few flat rectangles: the glyph is drawn
small with Pillow and its pixel runs are merged into rectangles. Names are put together from these glyphs in the
game, so any real business name in Latin, Greek or Cyrillic letters can be shown.

Font: Roboto Condensed Bold (SIL Open Font License 1.1, tools/signfont/RobotoCondensed-OFL.txt).
Icons: drawn for Cargo Earth below (own work, same licence as the mod).

  python3 tools/make-sign-font.py
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
FONT = ROOT / "tools" / "signfont" / "RobotoCondensed.ttf"
OUT = ROOT / "mod" / "cargo_earth" / "lua" / "ge" / "extensions" / "cargoEarth" / "signglyphs.lua"
SIZE = 44          # drawn at this size, then halved: smoother edges than drawing small
SCALE = 0.5
RANGES = [(0x20, 0x7E), (0xA0, 0x17F), (0x218, 0x21B), (0x386, 0x3CE), (0x400, 0x45F), (0x2013, 0x2014),
          (0x2018, 0x201E), (0x2022, 0x2022), (0x2026, 0x2026)]

# 14 x 14, '#' filled. Own drawings.
ICONS = {
    "food": [  # fork and knife
        "..............",
        "..#.#.#.....#.",
        "..#.#.#....##.",
        "..#.#.#...###.",
        "..#.#.#...###.",
        "..#####...###.",
        "...###....###.",
        "....#......##.",
        "....#......#..",
        "....#......#..",
        "....#......#..",
        "....#......#..",
        "....#......#..",
        "..............",
    ],
    "pizza": [
        "..............",
        ".############.",
        ".#..........#.",
        "..#.##..##.#..",
        "..#.##..##.#..",
        "...#......#...",
        "...#..##..#...",
        "....#.##.#....",
        "....#....#....",
        ".....#..#.....",
        ".....#..#.....",
        "......##......",
        "......##......",
        "..............",
    ],
    "burger": [
        "..............",
        "....######....",
        "..##########..",
        ".###.##.##.##.",
        ".############.",
        "..............",
        ".############.",
        ".############.",
        "..............",
        ".############.",
        "..............",
        ".############.",
        "..##########..",
        "..............",
    ],
    "cup": [  # coffee cup with steam
        "..............",
        "...#..#..#....",
        "..#..#..#.....",
        "...#..#..#....",
        "..............",
        ".##########...",
        ".###########..",
        ".##########.#.",
        ".##########.#.",
        ".###########..",
        "..########....",
        "...######.....",
        "#############.",
        "..............",
    ],
    "bowl": [  # bowl and chopsticks
        ".........#....",
        "..........#...",
        "...#.......#..",
        "....#.......#.",
        ".....#.......#",
        "......#.......",
        ".############.",
        ".############.",
        "..##########..",
        "..##########..",
        "...########...",
        "....######....",
        "....######....",
        "..............",
    ],
    "kebab": [  # skewer
        "......##......",
        "......##......",
        "....######....",
        "...########...",
        "....######....",
        "...########...",
        "....######....",
        "...########...",
        "....######....",
        "...########...",
        "....######....",
        "......##......",
        "......##......",
        "......##......",
    ],
    "beer": [  # mug
        "..............",
        "..#########...",
        ".###########..",
        ".###########..",
        ".##.#.#.#.###.",
        ".##.#.#.#.##.#",
        ".##.#.#.#.##.#",
        ".##.#.#.#.##.#",
        ".##.#.#.#.##.#",
        ".##.#.#.#.###.",
        ".##.#.#.#.##..",
        ".##########...",
        ".##########...",
        "..............",
    ],
    "cart": [  # shopping trolley
        "..............",
        "##............",
        ".#............",
        ".############.",
        ".##.#.#.#.###.",
        "..##########..",
        "..#.#.#.#.##..",
        "..#########...",
        "...#..........",
        "...#########..",
        "..............",
        "...##....##...",
        "...##....##...",
        "..............",
    ],
    "fuel": [  # pump
        "..............",
        ".#######......",
        ".#.....#.##...",
        ".#.....#..#...",
        ".#.....#..##..",
        ".#######...#..",
        ".#######...#..",
        ".#######...#..",
        ".########..#..",
        ".#######.#.#..",
        ".#######.#.#..",
        ".#######..#...",
        "#########.....",
        "..............",
    ],
    "bolt": [  # charger
        "..............",
        "........###...",
        ".......###....",
        "......###.....",
        ".....###......",
        "....#######...",
        "...#######....",
        "......###.....",
        ".....###......",
        "....###.......",
        "...###........",
        "..##..........",
        "..#...........",
        "..............",
    ],
    "wrench": [  # open-end spanner
        "..........#...",
        ".........##.#.",
        ".........#..##",
        ".........##.##",
        "........######",
        ".......#####..",
        "......###.....",
        ".....###......",
        "....###.......",
        "##.###........",
        "#####.........",
        "##..#.........",
        ".#.##.........",
        "..#...........",
    ],
    "box": [  # warehouse with a roller door
        "..............",
        "......##......",
        "....######....",
        "..##########..",
        "##############",
        ".############.",
        ".##........##.",
        ".##.######.##.",
        ".##........##.",
        ".##.######.##.",
        ".##........##.",
        ".##.######.##.",
        ".##........##.",
        "..............",
    ],
    "factory": [
        "..............",
        "..##..........",
        "..##..........",
        "..##..........",
        "..##..........",
        "..##.#...#....",
        "..##.##..##...",
        "..##.###.###..",
        ".############.",
        ".############.",
        ".##.##.##.###.",
        ".##.##.##.###.",
        ".############.",
        "..............",
    ],
}


def rectangles(image):
    """Merge matching horizontal runs across consecutive scanlines (as in the MIT Business Signs add-on)."""
    width, height = image.size
    pixels = image.tobytes()
    active, result = {}, []
    for y in range(height):
        row = b"\0" + pixels[y * width:(y + 1) * width] + b"\0"
        edges = [x for x in range(width + 1) if (row[x] >= 128) != (row[x + 1] >= 128)]
        current = set(zip(edges[::2], edges[1::2]))
        for left, right in sorted(active.keys() - current):
            result.append((left, active.pop((left, right)), right, y))
        for run in current:
            active.setdefault(run, y)
    result.extend((left, start, right, height) for (left, right), start in sorted(active.items()))
    return result


def main():
    font = ImageFont.truetype(str(FONT), SIZE)
    font.set_variation_by_axes([700])
    ascent, descent = font.getmetrics()
    cell_h = round((ascent + descent) * SCALE)
    glyphs = {}
    for low, high in RANGES:
        for code in range(low, high + 1):
            ch = chr(code)
            if font.getmask(ch).getbbox() is None and ch not in "  ":
                continue
            advance = font.getlength(ch)
            w = max(1, int(advance) + 8)
            image = Image.new("L", (w, ascent + descent))
            ImageDraw.Draw(image).text((4, ascent), ch, 255, font=font, anchor="ls")
            small = image.resize((max(1, round(w * SCALE)), cell_h), Image.Resampling.LANCZOS)
            rects = rectangles(small)
            off = 4 * SCALE
            parts = ["%g" % round(advance * SCALE, 2)]
            parts += ["%g,%d,%g,%d" % (l - off, t, r - off, b) for l, t, r, b in rects]
            glyphs[code] = " ".join(parts)
    icons = {}
    for name, rows in ICONS.items():
        assert len(rows) == 14 and all(len(r) == 14 for r in rows), name
        image = Image.new("L", (14, 14))
        for y, row in enumerate(rows):
            for x, c in enumerate(row):
                if c == "#":
                    image.putpixel((x, y), 255)
        icons[name] = " ".join("%d,%d,%d,%d" % r for r in rectangles(image))
    lines = [
        "-- cargoEarth/signglyphs: lettering and icons for the business signs, as rectangles (generated by",
        "-- tools/make-sign-font.py; do not edit). Letters: Roboto Condensed Bold, SIL Open Font License 1.1",
        "-- (art/cargoEarth/signs/RobotoCondensed-OFL.txt). Icons: Cargo Earth's own, 14 x 14.",
        "-- glyphs[codepoint] = 'advance l,t,r,b l,t,r,b ...' in pixels of a cell `height` tall, y down from its top;",
        "-- `baseline` is where the letters stand.",
        "local M = { height = %d, baseline = %g, icon = 14 }" % (cell_h, round(ascent * SCALE, 2)),
        "M.glyphs = {",
    ]
    for code in sorted(glyphs):
        lines.append("  [%d] = '%s'," % (code, glyphs[code]))
    lines.append("}")
    lines.append("M.icons = {")
    for name in ICONS:
        lines.append("  %s = '%s'," % (name, icons[name]))
    lines.append("}")
    lines.append("return M")
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    total = sum(len(g.split()) - 1 for g in glyphs.values())
    print(f"{len(glyphs)} glyphs, {total} rectangles ({total / len(glyphs):.1f} a glyph), cell {cell_h} px, {OUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()

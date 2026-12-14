#!/usr/bin/env python3
"""Build fonts/YoakeBlocks.ttf: the lock screen clock's digits, drawn like a terminal block clock.

Every glyph is a 3x5 grid of filled cells (the colon is 1x5), with one empty cell between glyphs, split half on
each side so a centred clock stays centred. Only 0-9, ':' and space exist; anything else falls back to another font.
Run it again after changing a glyph: python3 tools/make-blocks-font.py
"""
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

UPM = 1000
CELL_W, CELL_H = 120, 140  # cells a bit taller than wide, like the reference
OVERLAP = 4                # cells overlap slightly so antialiasing leaves no seams between them
GAP = CELL_W               # one empty cell between glyphs

GLYPHS = {
    "zero":  ["111", "101", "101", "101", "111"],
    "one":   ["001", "001", "001", "001", "001"],
    "two":   ["111", "001", "111", "100", "111"],
    "three": ["111", "001", "111", "001", "111"],
    "four":  ["101", "101", "111", "001", "001"],
    "five":  ["111", "100", "111", "001", "111"],
    "six":   ["111", "100", "111", "101", "111"],
    "seven": ["111", "001", "001", "001", "001"],
    "eight": ["111", "101", "111", "101", "111"],
    "nine":  ["111", "101", "111", "001", "111"],
    "colon": ["0", "1", "0", "1", "0"],
}
CMAP = {ord(str(i)): n for i, n in enumerate(GLYPHS) if n != "colon"}
CMAP[ord(":")] = "colon"
CMAP[ord(" ")] = "space"


def draw(rows):
    pen = TTGlyphPen(None)
    for r, row in enumerate(rows):
        y0 = (len(rows) - 1 - r) * CELL_H
        for c, on in enumerate(row):
            if on != "1":
                continue
            x0 = GAP // 2 + c * CELL_W
            x1, y1 = x0 + CELL_W + OVERLAP, y0 + CELL_H + OVERLAP
            xa, ya = max(x0 - OVERLAP, 0), max(y0 - OVERLAP, 0)
            # clockwise, as TrueType wants for filled outlines
            pen.moveTo((xa, ya))
            pen.lineTo((xa, y1))
            pen.lineTo((x1, y1))
            pen.lineTo((x1, ya))
            pen.closePath()
    return pen.glyph()


def main():
    out = Path(__file__).resolve().parent.parent / "fonts" / "YoakeBlocks.ttf"
    out.parent.mkdir(exist_ok=True)
    height = 5 * CELL_H

    order = [".notdef", "space", *GLYPHS]
    glyphs = {".notdef": TTGlyphPen(None).glyph(), "space": TTGlyphPen(None).glyph()}
    metrics = {".notdef": (GAP + 3 * CELL_W, 0), "space": (GAP + CELL_W, 0)}
    for name, rows in GLYPHS.items():
        glyphs[name] = draw(rows)
        # hmtx's left side bearing must be the outline's real left edge (renderers place the glyph by it), so a "1"
        # whose only column is the right one keeps its empty columns in front of it
        first_col = min(row.index("1") for row in rows if "1" in row)
        metrics[name] = (GAP + len(rows[0]) * CELL_W, max(GAP // 2 + first_col * CELL_W - OVERLAP, 0))

    fb = FontBuilder(UPM, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(CMAP)
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=height + 100, descent=-100)
    fb.setupNameTable({"familyName": "Yoake Blocks", "styleName": "Regular"})
    fb.setupOS2(sTypoAscender=height + 100, sTypoDescender=-100, usWinAscent=height + 100, usWinDescent=100,
                sCapHeight=height, sxHeight=height)
    fb.setupPost(isFixedPitch=0)
    fb.save(out)
    print(out)


if __name__ == "__main__":
    main()

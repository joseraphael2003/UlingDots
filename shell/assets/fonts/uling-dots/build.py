"""Build UlingDots-Regular.otf from glyphs.json. Run: uvx --from fonttools python build.py"""
import json
from pathlib import Path
from fontTools.fontBuilder import FontBuilder
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.agl import UV2AGL
from fontTools.pens.t2CharStringPen import T2CharStringPen

HERE = Path(__file__).parent
PITCH = 100  # units per grid step; 7 cap rows = 700
font = json.loads((HERE / "glyphs.json").read_text())
base = font["baseline_row"]


def dots(glyph):
    if "points" in glyph:
        return [tuple(p) for p in glyph["points"]]
    return [(c, r) for r, row in enumerate(glyph["rows"]) for c, bit in enumerate(row) if bit == "1"]


def gap(a, b):
    return min((((x - u) ** 2 + (y - v) ** 2) ** 0.5 for x, y in a for u, v in b), default=99)


glyphs = font["glyphs"]
shape = {ch: dots(g) for ch, g in glyphs.items()}
for ch, pts in shape.items():
    close = min((gap([p], pts[:i]) for i, p in enumerate(pts) if i), default=9)
    assert close >= 0.99, f"dots touch in {ch!r}: {close:.2f}"

name = {ch: UV2AGL.get(ord(ch), f"uni{ord(ch):04X}") for ch in glyphs}
order = [".notdef"] + [name[ch] for ch in glyphs]
cmap = {ord(ch): name[ch] for ch in glyphs} | {0xA0: "space"}
if "µ" in glyphs:
    cmap[0x3BC] = name["µ"]

def outline(width, pts, radius):
    pen, k = T2CharStringPen(width, None), radius * 0.5522847
    for x, y in pts:
        x, y, r = (x + 0.5) * PITCH, (base - y + 0.5) * PITCH, radius
        pen.moveTo((x + r, y))
        pen.curveTo((x + r, y + k), (x + k, y + r), (x, y + r))
        pen.curveTo((x - k, y + r), (x - r, y + k), (x - r, y))
        pen.curveTo((x - r, y - k), (x - k, y - r), (x, y - r))
        pen.curveTo((x + k, y - r), (x + r, y - k), (x + r, y))
        pen.closePath()
    return pen.getCharString()


# Kerning moves by whole grid steps and leaves at least one empty step between dots. Letters, and a
# degree sign after a digit; never digit against digit, so clocks keep their width.
pairs = []
for a in glyphs:
    for b in glyphs:
        if not ((a.isascii() and a.isalpha() and b.isascii() and b.isalpha()) or (a in "0123456789" and b == "°")):
            continue
        step = glyphs[a]["advance"]
        if gap(shape[a], [(x + step - 1, y) for x, y in shape[b]]) >= 2:
            pairs.append(f"pos {name[a]} {name[b]} -{PITCH};")

for style, dot in (("Regular", font["dot_size_fraction"]), ("Bold", 1.0)):
    radius = dot * PITCH / 2
    fb = FontBuilder(1000, isTTF=False)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(cmap)
    adv = {name[ch]: glyphs[ch]["advance"] * PITCH for ch in glyphs} | {".notdef": 600}
    fb.setupCFF(f"UlingDots-{style}", {"FullName": f"Uling Dots {style}"},
                {".notdef": outline(600, [], radius)} | {name[ch]: outline(adv[name[ch]], pts, radius) for ch, pts in shape.items()}, {})
    left = {name[ch]: round(min((x for x, _ in pts), default=0) * PITCH + PITCH / 2 - radius) for ch, pts in shape.items()}
    fb.setupHorizontalMetrics({n: (adv[n], left.get(n, 0)) for n in order})
    fb.setupHorizontalHeader(ascent=750, descent=-200)
    fb.setupNameTable({"familyName": "Uling Dots", "styleName": style, "psName": f"UlingDots-{style}",
                       "uniqueFontIdentifier": f"UlingDots-{style} 1.0", "fullName": f"Uling Dots {style}", "version": "Version 1.000"})
    fb.setupOS2(version=4, sTypoAscender=750, sTypoDescender=-200, sTypoLineGap=0, usWinAscent=1101, usWinDescent=300,
                sCapHeight=700, sxHeight=500, fsSelection=0x20 if style == "Bold" else 0x40,
                usWeightClass=700 if style == "Bold" else 400)
    fb.font["head"].macStyle = 1 if style == "Bold" else 0
    fb.setupPost()
    addOpenTypeFeaturesFromString(fb.font, "languagesystem DFLT dflt; languagesystem latn dflt;\nfeature kern {\n" + "\n".join(pairs) + "\n} kern;")
    out = HERE / f"UlingDots-{style}.otf"
    fb.save(out)
    print(out.name, out.stat().st_size, "bytes,", len(glyphs), "characters,", len(pairs), "kerning pairs")

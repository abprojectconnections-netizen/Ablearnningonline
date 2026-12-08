"""Build the certificate font from Sarabun (SIL OFL 1.1).

go-pdf/fpdf draws glyphs without OpenType positioning, so a Thai tone mark
after an upper vowel (e.g. ที่, เริ่ม) or before SARA AM (น้ำ) is drawn at
its normal height and hides inside the vowel. This adds raised copies of
the tone marks at private-use code points U+F713-U+F717 (composite glyphs:
the original outline moved up), which internal/certificate/thai.go
substitutes before printing. The family is renamed (modified version).

  pip install fonttools
  python3 scripts/fonts/build_cert_font.py <Sarabun-Regular.ttf> <Sarabun-Bold.ttf> <outdir>
"""
import sys
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._g_l_y_f import Glyph, GlyphComponent

TONES = [0x0E48, 0x0E49, 0x0E4A, 0x0E4B, 0x0E4C]   # mai ek .. thanthakhat
UPPER = [0x0E31, 0x0E34, 0x0E35, 0x0E36, 0x0E37, 0x0E47, 0x0E4D]
PUA_BASE = 0xF713
FAMILY = "AB Cert Sans"


def build(src, dst, style):
    f = TTFont(src)
    cmap = f.getBestCmap()
    glyf, hmtx = f["glyf"], f["hmtx"]

    def bounds(cp):
        g = glyf[cmap[cp]]
        g.recalcBounds(glyf)
        return g.yMin, g.yMax

    top_of_upper = max(bounds(cp)[1] for cp in UPPER)
    gap = int(f["head"].unitsPerEm * 0.04)
    for i, cp in enumerate(TONES):
        base = cmap[cp]
        y_min, _ = bounds(cp)
        shift = max(0, top_of_upper + gap - y_min)
        name = base + ".raised"
        comp = GlyphComponent()
        comp.glyphName, comp.x, comp.y, comp.flags = base, 0, shift, 0x4  # ROUND_XY_TO_GRID
        g = Glyph()
        g.numberOfContours = -1
        g.components = [comp]
        glyf[name] = g  # also appends the name to the glyph order
        hmtx[name] = hmtx[base]
        for table in f["cmap"].tables:
            if table.isUnicode():
                table.cmap[PUA_BASE + i] = name
    f["maxp"].numGlyphs = len(f.getGlyphOrder())
    # OpenType layout refers to glyph ids; drop it (fpdf ignores it anyway).
    for t in ("GSUB", "GPOS", "GDEF"):
        if t in f:
            del f[t]

    full = f"{FAMILY} {style}"
    ps = f"ABCertSans-{style}"
    for rec in f["name"].names:
        if rec.nameID in (1, 16):
            rec.string = FAMILY
        elif rec.nameID in (4,):
            rec.string = full
        elif rec.nameID in (6,):
            rec.string = ps
        elif rec.nameID == 3:
            rec.string = f"{ps}; modified from Sarabun for AB LEARNING certificates"
    f.save(dst)
    print(f"{dst}: tone marks raised to clear y={top_of_upper} (+{gap})")


if __name__ == "__main__":
    regular, bold, outdir = sys.argv[1:4]
    build(regular, f"{outdir}/ABCertSans-Regular.ttf", "Regular")
    build(bold, f"{outdir}/ABCertSans-Bold.ttf", "Bold")

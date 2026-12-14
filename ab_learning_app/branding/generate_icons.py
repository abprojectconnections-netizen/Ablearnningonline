#!/usr/bin/env python3
"""Generate the AB LEARNING icon set from vector masters.

Usage (from ab_learning_app/):
    pip install cairosvg fonttools pillow
    python3 branding/generate_icons.py [--source-jpg PATH]

Writes the SVG masters to branding/svg/, the platform icon sets to
branding/android/ and branding/ios/, and wires the web, Windows and in-app
assets (web/, windows/runner/resources/, assets/branding/).

The letter "B" and the favicon "AB" use Inter Black outlines (SIL OFL), which
are embedded as paths so the SVGs render the same everywhere.
"""
import argparse
import io
import json
import os
import sys

import cairosvg
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
FONT_CANDIDATES = [
    os.environ.get("AB_ICON_FONT", ""),
    "/usr/share/fonts/opentype/inter/Inter-Black.otf",
]

NAVY_DARK = "#00102E"
NAVY = "#0A2257"
BLUE_LIGHT = "#4FB6FF"
BLUE = "#1F7BFF"
BLUE_DEEP = "#1746C9"
WHITE = "#F5F8FF"


def _font():
    for path in FONT_CANDIDATES:
        if path and os.path.exists(path):
            return TTFont(path)
    sys.exit("Inter Black not found; set AB_ICON_FONT to its path")


def glyph_path(font, char, x, y_baseline, cap_height_px):
    """SVG path for `char`, scaled so the cap height is `cap_height_px`,
    with its left ink edge at `x` and baseline at `y_baseline`."""
    gs = font.getGlyphSet()
    name = font.getBestCmap()[ord(char)]
    cap = font["OS/2"].sCapHeight
    s = cap_height_px / cap
    bp = BoundsPen(gs)
    gs[name].draw(bp)
    xmin = bp.bounds[0]
    pen = SVGPathPen(gs)
    gs[name].draw(pen)
    tx = x - xmin * s
    transform = f"translate({tx:.2f},{y_baseline:.2f}) scale({s:.5f},{-s:.5f})"
    width = (bp.bounds[2] - bp.bounds[0]) * s
    return pen.getCommands(), transform, width


DEFS = f"""
  <defs>
    <radialGradient id="bg" cx="50%" cy="38%" r="75%">
      <stop offset="0" stop-color="{NAVY}"/>
      <stop offset="1" stop-color="{NAVY_DARK}"/>
    </radialGradient>
    <linearGradient id="blue" x1="0" y1="0" x2="0.35" y2="1">
      <stop offset="0" stop-color="{BLUE_LIGHT}"/>
      <stop offset="0.55" stop-color="{BLUE}"/>
      <stop offset="1" stop-color="{BLUE_DEEP}"/>
    </linearGradient>
    <linearGradient id="cap" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{BLUE_LIGHT}"/>
      <stop offset="1" stop-color="{BLUE}"/>
    </linearGradient>
  </defs>"""


def mark_group(font):
    """The A+B+graduation-cap mark, drawn in a 1000x1000 box."""
    b_d, b_tf, b_w = glyph_path(font, "B", 560, 930, 520)
    # Stylised "A": no crossbar; its right leg tucks behind the "B" (as in
    # the logo). Shift both letters so the pair is centred in the box.
    dx = (1000 - (560 + b_w) - 70) / 2
    b_d, b_tf, _ = glyph_path(font, "B", 560 + dx, 930, 520)
    a = (f"M{70+dx},930 L{300+dx},370 L{452+dx},370 L{682+dx},930 "
         f"L{530+dx},930 L{376+dx},556 L{222+dx},930 Z")
    cap_top = "M500,70 L905,212 L500,354 L95,212 Z"
    cap_band = "M262,262 L262,372 Q500,452 738,372 L738,262 L500,346 Z"
    tassel = (
        f'<path d="M842,232 L842,408" stroke="{BLUE_LIGHT}" stroke-width="16" '
        'stroke-linecap="round" fill="none"/>'
        f'<path d="M842,396 L872,486 L812,486 Z" fill="{BLUE_LIGHT}"/>'
    )
    return f"""
    <path d="{a}" fill="url(#blue)"/>
    <path d="{b_d}" transform="{b_tf}" fill="{NAVY_DARK}" stroke="{NAVY_DARK}" stroke-width="{36 * font['OS/2'].sCapHeight / 520:.0f}" stroke-linejoin="round"/>
    <path d="{b_d}" transform="{b_tf}" fill="{WHITE}"/>
    <path d="{cap_band}" fill="{BLUE_DEEP}" stroke="{NAVY_DARK}" stroke-width="18" stroke-linejoin="round"/>
    <path d="{cap_top}" fill="url(#cap)" stroke="{NAVY_DARK}" stroke-width="18" stroke-linejoin="round"/>
    {tassel}"""


def svg(body, size=1024):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
        f'viewBox="0 0 {size} {size}">{DEFS}{body}\n</svg>\n'
    )


def placed(mark, scale, size=1024):
    off = (size - 1000 * scale) / 2
    return f'\n  <g transform="translate({off:.1f},{off:.1f}) scale({scale})">{mark}\n  </g>'


def masters(font):
    mark = mark_group(font)
    rounded_bg = '\n  <rect width="1024" height="1024" rx="224" fill="url(#bg)"/>'
    full_bg = '\n  <rect width="1024" height="1024" fill="url(#bg)"/>'
    # Favicon: just a bold "AB" (detail disappears at 16-48 px).
    a_d, a_tf, a_w = glyph_path(font, "A", 0, 0, 1)
    gap = 40
    cap_h = 560
    a_d, a_tf, a_w = glyph_path(font, "A", 0, 0, cap_h)
    b_d, b_tf, b_w = glyph_path(font, "B", 0, 0, cap_h)
    left = (1024 - (a_w + gap + b_w)) / 2
    base = 512 + cap_h / 2
    a_d, a_tf, _ = glyph_path(font, "A", left, base, cap_h)
    b_d, b_tf, _ = glyph_path(font, "B", left + a_w + gap, base, cap_h)
    favicon = (
        rounded_bg
        + f'\n  <path d="{a_d}" transform="{a_tf}" fill="url(#blue)"/>'
        + f'\n  <path d="{b_d}" transform="{b_tf}" fill="{WHITE}"/>'
    )
    return {
        # Rounded tile: web icons, Android legacy, Windows, in-app mark.
        "app_icon_rounded": svg(rounded_bg + placed(mark, 0.74)),
        # Full-bleed: iOS (no transparency allowed), maskable web icons.
        # Mark kept inside the 80% safe circle.
        "app_icon_fullbleed": svg(full_bg + placed(mark, 0.60)),
        # Android adaptive foreground (108dp canvas, 66dp safe zone).
        "android_adaptive_foreground": svg(placed(mark, 0.54)),
        "favicon": svg(favicon),
    }


def render(svg_text, px):
    png = cairosvg.svg2png(bytestring=svg_text.encode(), output_width=px, output_height=px)
    return Image.open(io.BytesIO(png)).convert("RGBA")


def save(img, path, rgb=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if rgb:
        img = img.convert("RGB")
    img.save(path, optimize=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source-jpg", help="logo board JPEG to crop the full logos from")
    args = ap.parse_args()

    font = _font()
    m = masters(font)
    for name, text in m.items():
        os.makedirs(os.path.join(HERE, "svg"), exist_ok=True)
        with open(os.path.join(HERE, "svg", f"{name}.svg"), "w") as f:
            f.write(text)

    rounded, full, fg, fav = (m["app_icon_rounded"], m["app_icon_fullbleed"],
                              m["android_adaptive_foreground"], m["favicon"])

    # --- Generic PNG sizes ---------------------------------------------------
    for px in (1024, 512, 256, 192, 128):
        save(render(rounded, px), os.path.join(HERE, "png", f"app_icon_{px}.png"))
    for px in (16, 32, 48, 64, 180):
        save(render(fav, px), os.path.join(HERE, "png", f"favicon_{px}.png"))

    # --- Web -----------------------------------------------------------------
    web = os.path.join(APP, "web")
    save(render(fav, 32), os.path.join(web, "favicon.png"))
    fav_big = render(fav, 256)
    fav_big.save(os.path.join(web, "favicon.ico"), sizes=[(16, 16), (32, 32), (48, 48)])
    with open(os.path.join(web, "favicon.svg"), "w") as f:
        f.write(fav)
    save(render(rounded, 192), os.path.join(web, "icons", "Icon-192.png"))
    save(render(rounded, 512), os.path.join(web, "icons", "Icon-512.png"))
    save(render(full, 192), os.path.join(web, "icons", "Icon-maskable-192.png"), rgb=True)
    save(render(full, 512), os.path.join(web, "icons", "Icon-maskable-512.png"), rgb=True)
    save(render(full, 180), os.path.join(web, "icons", "apple-touch-icon.png"), rgb=True)

    # --- Windows ---------------------------------------------------------------
    render(rounded, 256).save(
        os.path.join(APP, "windows", "runner", "resources", "app_icon.ico"),
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )

    # --- In-app ----------------------------------------------------------------
    assets = os.path.join(APP, "assets", "branding")
    save(render(rounded, 256), os.path.join(assets, "app_icon.png"))
    save(render(rounded, 512), os.path.join(assets, "2.0x", "app_icon.png"))
    save(render(rounded, 768), os.path.join(assets, "3.0x", "app_icon.png"))

    # --- Android (drop into android/app/src/main/res once the platform exists) --
    res = os.path.join(HERE, "android", "res")
    for density, px in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        save(render(rounded, px), os.path.join(res, f"mipmap-{density}", "ic_launcher.png"))
    for density, px in (("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)):
        save(render(fg, px), os.path.join(res, f"mipmap-{density}", "ic_launcher_foreground.png"))
    os.makedirs(os.path.join(res, "mipmap-anydpi-v26"), exist_ok=True)
    with open(os.path.join(res, "mipmap-anydpi-v26", "ic_launcher.xml"), "w") as f:
        f.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            '</adaptive-icon>\n'
        )
    os.makedirs(os.path.join(res, "values"), exist_ok=True)
    with open(os.path.join(res, "values", "ic_launcher_background.xml"), "w") as f:
        f.write(
            '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            f'    <color name="ic_launcher_background">{NAVY_DARK}</color>\n</resources>\n'
        )
    save(render(rounded, 512), os.path.join(HERE, "android", "play_store_512.png"))

    # --- iOS AppIcon.appiconset (opaque, full-bleed; iOS rounds the corners) ---
    ios = os.path.join(HERE, "ios", "AppIcon.appiconset")
    specs = [  # (idiom, size pt, scale)
        ("iphone", 20, 2), ("iphone", 20, 3), ("iphone", 29, 2), ("iphone", 29, 3),
        ("iphone", 40, 2), ("iphone", 40, 3), ("iphone", 60, 2), ("iphone", 60, 3),
        ("ipad", 20, 1), ("ipad", 20, 2), ("ipad", 29, 1), ("ipad", 29, 2),
        ("ipad", 40, 1), ("ipad", 40, 2), ("ipad", 76, 1), ("ipad", 76, 2),
        ("ipad", 83.5, 2), ("ios-marketing", 1024, 1),
    ]
    images = []
    for idiom, pt, scale in specs:
        px = int(round(pt * scale))
        pt_s = f"{pt:g}"
        fname = f"Icon-App-{pt_s}x{pt_s}@{scale}x.png"
        save(render(full, px), os.path.join(ios, fname), rgb=True)
        images.append({"size": f"{pt_s}x{pt_s}", "idiom": idiom,
                       "filename": fname, "scale": f"{scale}x"})
    with open(os.path.join(ios, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"version": 1, "author": "xcode"}}, f, indent=2)
        f.write("\n")

    # --- Full logos cropped from the approved logo board -----------------------
    if args.source_jpg:
        board = Image.open(args.source_jpg).convert("RGB")
        logos = os.path.join(HERE, "logo")
        os.makedirs(logos, exist_ok=True)
        # Option 1 (dark, primary) and option 2 (light background).
        for name, box in (("ab_learning_logo_dark", (0, 0, 320, 510)),
                          ("ab_learning_logo_light", (322, 0, 622, 510))):
            tile = board.crop(box)
            tile.save(os.path.join(logos, f"{name}.png"), optimize=True)
            tile.resize((tile.width * 2, tile.height * 2), Image.LANCZOS).save(
                os.path.join(logos, f"{name}@2x.png"), optimize=True)
    print("done")


if __name__ == "__main__":
    main()

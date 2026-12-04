#!/usr/bin/env python3
"""Generate the five Control Center glyphs as 180x180 white template PNGs."""
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

S = 4                      # supersample factor
CANVAS = 180
W = CANVAS * S
OUT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WHITE = (255, 255, 255, 255)
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"


def canvas():
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def save(im, path):
    """Write @3x (180px) plus a matching @2x (120px) variant."""
    small = im.resize((CANVAS, CANVAS), Image.LANCZOS)
    small.save(path, "PNG")
    half = im.resize((CANVAS * 2 // 3, CANVAS * 2 // 3), Image.LANCZOS)
    half.save(path.replace("@3x", "@2x"), "PNG")
    print("wrote", path, small.size)


# ── 1. Personal hotspot: dot + three radiating arcs ──────────────────────
def hotspot():
    im, d = canvas()
    cx, cy = W // 2, int(W * 0.74)
    # device body — distinguishes it from the plain Wi-Fi toggle
    d.rounded_rectangle([cx - 34 * S, cy - 26 * S, cx + 34 * S, cy + 26 * S],
                        radius=10 * S, fill=WHITE)
    # three arcs radiating upward out of the device
    for r in (56, 86, 116):
        rr = r * S
        d.arc([cx - rr, cy - rr, cx + rr, cy + rr], 208, 332,
              fill=WHITE, width=19 * S)
    save(im, os.path.join(OUT, "PersonalHotspotCC/Resources/Icon@3x.png"))


# ── 2. Screenshot clean: photo frame + check badge ───────────────────────
def screenshot():
    im, d = canvas()
    x0, y0, x1, y1 = 26 * S, 32 * S, 154 * S, 136 * S
    d.rounded_rectangle([x0, y0, x1, y1], radius=18 * S, outline=WHITE, width=12 * S)

    # mountain
    d.polygon([(x0 + 8 * S, y1 - 10 * S),
               (x0 + 44 * S, y1 - 44 * S),
               (x0 + 74 * S, y1 - 10 * S)], fill=WHITE)
    d.polygon([(x0 + 52 * S, y1 - 10 * S),
               (x0 + 84 * S, y1 - 46 * S),
               (x1 - 8 * S, y1 - 10 * S)], fill=WHITE)
    # sun
    d.ellipse([x1 - 46 * S, y0 + 12 * S, x1 - 26 * S, y0 + 32 * S], fill=WHITE)

    # check badge, knocked out of the frame then drawn solid
    bx, by, br = 142 * S, 142 * S, 34 * S
    d.ellipse([bx - br - 8 * S, by - br - 8 * S, bx + br + 8 * S, by + br + 8 * S],
              fill=(0, 0, 0, 0))
    d.ellipse([bx - br, by - br, bx + br, by + br], fill=WHITE)
    d.line([(bx - 16 * S, by + 2 * S), (bx - 4 * S, by + 15 * S),
            (bx + 18 * S, by - 13 * S)], fill=(0, 0, 0, 0), width=13 * S, joint="curve")
    save(im, os.path.join(OUT, "ScreenshotCleanCC/Resources/Icon@3x.png"))


# ── 3. Quantumult X: ring with a bolt (proxy badge) ──────────────────────
def quantumult():
    im, d = canvas()
    pad = 16 * S
    d.ellipse([pad, pad, W - pad, W - pad], outline=WHITE, width=13 * S)
    bolt = [(0.56, 0.18), (0.34, 0.55), (0.47, 0.55),
            (0.42, 0.82), (0.67, 0.44), (0.53, 0.44)]
    d.polygon([(x * W, y * W) for x, y in bolt], fill=WHITE)
    save(im, os.path.join(OUT, "QuantumultXCC/Resources/Icon@3x.png"))


# ── 4. Shadowrocket: white silhouette of the existing rocket asset ───────
def shadowrocket():
    src = os.path.join(OUT, "ShadowrocketCC/Resources/Icon@3x.png")
    rocket = Image.open(src).convert("RGBA")
    # Use the source alpha as a mask so the logo keeps its shape but becomes a
    # template glyph that the system tints (white in CC, dark in Settings).
    alpha = rocket.split()[-1]
    bbox = alpha.getbbox()
    alpha = alpha.crop(bbox)
    side = max(alpha.size)
    square = Image.new("L", (side, side), 0)
    square.paste(alpha, ((side - alpha.size[0]) // 2, (side - alpha.size[1]) // 2))
    square = square.resize((int(W * 0.84), int(W * 0.84)), Image.LANCZOS)
    # thicken the thin strokes a little so it survives at 26pt
    square = square.filter(ImageFilter.MaxFilter(3))

    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    layer = Image.new("RGBA", square.size, WHITE)
    im.paste(layer, ((W - square.size[0]) // 2, (W - square.size[1]) // 2), square)
    im.save("/tmp/sr_glyph.png")
    save(im, os.path.join(OUT, "ShadowrocketCC/Resources/Icon@3x.png"))


# ── 5. Network mode: "4G" / "5G" ─────────────────────────────────────────
def netmode():
    for text, name in (("4G", "Icon4G@3x.png"), ("5G", "Icon5G@3x.png")):
        im, d = canvas()
        size = 96 * S
        font = ImageFont.truetype(FONT, size)
        while d.textlength(text, font=font) > W * 0.80:
            size -= 2 * S
            font = ImageFont.truetype(FONT, size)
        l, t, r, b = d.textbbox((0, 0), text, font=font)
        d.text(((W - (r - l)) / 2 - l, (W - (b - t)) / 2 - t), text,
               font=font, fill=WHITE)
        save(im, os.path.join(OUT, "NetworkModeCC/Resources/" + name))


if __name__ == "__main__":
    hotspot()
    screenshot()
    quantumult()
    shadowrocket()
    netmode()

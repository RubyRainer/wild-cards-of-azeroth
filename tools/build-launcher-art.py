"""Draws the launcher's own art: the background behind the window and the app icon.

    python tools/build-launcher-art.py

Writes tools/launcher/art/background.jpg (1536x1024), icon.png (1024x1024)
and icon.ico. Like the addon textures, everything is drawn here from shapes
and noise, reusing the card frames of build-wildcards-textures.py, so the
output is ours to ship. The launcher draws its title over the top left and
its news panel over the right, so the cards sit left of centre.
"""

import importlib.util
import math
import os

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "launcher", "art")

_spec = importlib.util.spec_from_file_location("wctex", os.path.join(HERE, "build-wildcards-textures.py"))
tex = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tex)

SS = tex.SS
CW, CH = tex.CARD_W * SS, tex.CARD_H * SS      # a card at supersampled size
RNG = np.random.default_rng(2026)


# ---------------------------------------------------------------------------
# Cards
# ---------------------------------------------------------------------------

def radial(w, h, cx, cy, r, power=2.0):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / r
    return np.clip(1.0 - d, 0, 1) ** power


def glyph_layer(kind, color):
    """A school glyph in the middle of a card, RGBA at the card's supersampled size."""
    W, H = 256 * SS, 512 * SS
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy = 128 * SS, 188 * SS
    s = SS
    gold = (238, 196, 104, 255)
    light = tuple(min(255, int(c * 255 * 0.55 + 255 * 0.45)) for c in color) + (255,)
    if kind == "fire":
        def tongue(scale, fill, ox=0.0, oy=0.0, tilt=0.0):
            """A flame tongue: a teardrop with its point up, leaning by `tilt` radians."""
            pts = []
            for i in range(120):
                t = i / 120 * 2 * math.pi
                x = math.sin(t) * math.sin(t / 2) ** 2.2 * 40 * scale
                up = math.cos(t) * 70 * scale             # the point (t = 0) up, the base round
                if up < 0:
                    up *= 0.62
                x, up = x * math.cos(tilt) - up * math.sin(tilt), x * math.sin(tilt) + up * math.cos(tilt)
                pts.append((cx + (ox + x) * s, cy + (oy - up + 20 * scale) * s))
            d.polygon(pts, fill=fill)
        tongue(0.62, gold, -26, 10, 0.42)
        tongue(0.62, gold, 26, 10, -0.42)
        tongue(1.0, gold)
        tongue(0.58, light, 0, 14)
    elif kind == "frost":
        w = int(6 * s)
        for k in range(6):
            a = k * math.pi / 3
            ex, ey = cx + math.cos(a) * 64 * s, cy + math.sin(a) * 64 * s
            d.line([(cx, cy), (ex, ey)], fill=gold, width=w)
            for f in (0.45, 0.72):
                bx, by = cx + math.cos(a) * 64 * f * s, cy + math.sin(a) * 64 * f * s
                for side in (-1, 1):
                    b = a + side * math.pi / 4
                    d.line([(bx, by), (bx + math.cos(b) * 20 * s, by + math.sin(b) * 20 * s)], fill=gold, width=int(4.5 * s))
            tex.diamond(d, ex, ey, 7 * s, light)
        tex.diamond(d, cx, cy, 14 * s, light)
    elif kind == "nature":
        pts = []
        for i in range(61):
            t = i / 60
            y = cy - 70 * s + t * 140 * s
            x = math.sin(t * math.pi) * 42 * s
            pts.append((cx + x, y))
        for i in range(60, -1, -1):
            t = i / 60
            y = cy - 70 * s + t * 140 * s
            pts.append((cx - math.sin(t * math.pi) * 42 * s, y))
        d.polygon(pts, fill=gold)
        d.line([(cx, cy - 62 * s), (cx, cy + 86 * s)], fill=light, width=int(4 * s))
        for k in range(4):
            y = cy - 34 * s + k * 26 * s
            d.line([(cx, y + 14 * s), (cx + 26 * s, y - 6 * s)], fill=light, width=int(3 * s))
            d.line([(cx, y + 14 * s), (cx - 26 * s, y - 6 * s)], fill=light, width=int(3 * s))
    elif kind == "arcane":
        d.ellipse([cx - 66 * s, cy - 66 * s, cx + 66 * s, cy + 66 * s], outline=gold, width=int(4 * s))
        pts = []
        for i in range(8):
            r = (60 if i % 2 == 0 else 16) * s
            a = -math.pi / 2 + i * math.pi / 4
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
        d.polygon(pts, fill=gold)
        d.ellipse([cx - 11 * s, cy - 11 * s, cx + 11 * s, cy + 11 * s], fill=light)
        for i in range(8):
            a = i * math.pi / 4 + math.pi / 8
            tex.diamond(d, cx + math.cos(a) * 66 * s, cy + math.sin(a) * 66 * s, 6 * s, light)
    elif kind == "shadow":
        d.ellipse([cx - 62 * s, cy - 62 * s, cx + 62 * s, cy + 62 * s], fill=gold)
        d.ellipse([cx - 40 * s, cy - 76 * s, cx + 76 * s, cy + 46 * s], fill=(0, 0, 0, 0))
        for (x, y, r) in ((30, -20, 7), (44, 18, 5), (12, 34, 4)):
            tex.diamond(d, cx + x * s, cy + y * s, r * s, light)
    # A soft halo of the school's colour behind the glyph.
    halo = radial(W, H, cx, cy, 120 * s, 1.6)
    glow = tex.rgba(np.ones((H, W, 3)) * np.array(color), halo * 0.85)
    return tex.over(glow, layer)


def card_front(kind, color):
    W, H = 256 * SS, 512 * SS
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    top = tuple(0.10 + 0.22 * c for c in color)
    bottom = tuple(0.03 + 0.05 * c for c in color)
    img = tex.over(img, tex.card_field(top, bottom))
    img = tex.over(img, glyph_layer(kind, color))
    deco = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(deco)
    tex.filigree(d, (20, 20, tex.CARD_W - 20, tex.CARD_H - 20), (214, 170, 80, 210))
    d.rounded_rectangle([v * SS for v in (15, 15, tex.CARD_W - 15, tex.CARD_H - 15)], radius=8 * SS,
                        outline=(150, 110, 45, 170), width=max(1, int(1.2 * SS)))
    # A name plate and two lines of "text" below the glyph.
    d.rounded_rectangle([v * SS for v in (46, 292, 210, 314)], radius=4 * SS, fill=(20, 14, 10, 200),
                        outline=(200, 156, 70, 220), width=max(1, int(1.2 * SS)))
    for y, w in ((328, 64), (342, 48)):
        d.line([((128 - w) * SS, y * SS), ((128 + w) * SS, y * SS)], fill=(170, 132, 70, 120), width=int(2.4 * SS))
    img = tex.over(img, deco)
    img = tex.over(img, tex.gold_band(256, 512, tex.FRAME, tex.INNER, 16, 10))
    return img.crop((0, 0, CW, CH))


def card_back():
    keep = tex.shrink
    tex.shrink = lambda img, w, h: img      # keep the supersampled card
    try:
        img = tex.card_back()
    finally:
        tex.shrink = keep
    return img.crop((0, 0, CW, CH))


def place(canvas, card, cx, cy, width, angle, shadow=0.65):
    """Rotates a card to `angle` degrees and centres it at (cx, cy), with a drop shadow."""
    h = int(width * CH / CW)
    c = card.resize((width, h), Image.LANCZOS).rotate(angle, resample=Image.BICUBIC, expand=True)
    x, y = int(cx - c.width / 2), int(cy - c.height / 2)
    if shadow:
        a = c.split()[3].filter(ImageFilter.GaussianBlur(width * 0.06))
        sh = Image.new("RGBA", c.size, (0, 0, 0, 0))
        sh.putalpha(a.point(lambda v: int(v * shadow)))
        canvas.alpha_composite(sh, (x + int(width * 0.04), y + int(width * 0.07)))
    canvas.alpha_composite(c, (x, y))


# ---------------------------------------------------------------------------
# Background
# ---------------------------------------------------------------------------

def background():
    k = 2                                   # draw at twice the size, then shrink
    W, H = 1536 * k, 1024 * k
    fx, fy = 690 * k, 610 * k               # the fan's middle

    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.sqrt(((xx - fx) / W) ** 2 + ((yy - fy) / H) ** 2)
    base = np.array([0.020, 0.018, 0.026]) + np.array([0.16, 0.11, 0.06]) * np.clip(1 - d * 1.7, 0, 1)[..., None] ** 1.5
    grain = tex.noise(H, W, 0.05, blur=2.0)
    base = base * (1 + grain[..., None] * 1.6)
    img = tex.rgba(base, np.ones((H, W)))

    # Rays out of the middle.
    rays = Image.new("L", (W, H), 0)
    rd = ImageDraw.Draw(rays)
    for i in range(36):
        a = i / 36 * 2 * math.pi + 0.05
        spread = 0.035 if i % 2 else 0.02
        R = 1600 * k
        rd.polygon([(fx, fy), (fx + R * math.cos(a - spread), fy + R * math.sin(a - spread)),
                    (fx + R * math.cos(a + spread), fy + R * math.sin(a + spread))], fill=255)
    rays = rays.filter(ImageFilter.GaussianBlur(14 * k))
    fade = radial(W, H, fx, fy, 900 * k, 1.4)
    img = tex.over(img, tex.rgba(np.ones((H, W, 3)) * np.array([1.0, 0.78, 0.40]), tex.arr(rays) * fade * 0.16))

    # A ring of runes behind the cards.
    ring = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    r = ImageDraw.Draw(ring)
    gold = (226, 182, 96, 255)
    for rad, wdt in ((430, 3), (455, 1.5), (520, 1.2)):
        R = rad * k
        r.ellipse([fx - R, fy - R, fx + R, fy + R], outline=gold, width=max(1, int(wdt * k)))
    for i in range(72):
        a = i / 72 * 2 * math.pi
        R0, R1 = 430 * k, (455 if i % 6 else 470) * k
        r.line([(fx + R0 * math.cos(a), fy + R0 * math.sin(a)), (fx + R1 * math.cos(a), fy + R1 * math.sin(a))],
               fill=gold, width=max(1, int(1.4 * k)))
    for i in range(12):
        a = i / 12 * 2 * math.pi + math.pi / 12
        tex.diamond(r, fx + 488 * k * math.cos(a), fy + 488 * k * math.sin(a), 9 * k, gold)
    ring = ring.filter(ImageFilter.GaussianBlur(1.2 * k))
    ra = np.asarray(ring, np.float32) / 255
    ring_a = ra[..., 3] * 0.30 * radial(W, H, fx, fy, 1100 * k, 0.6)
    img = tex.over(img, tex.rgba(ra[..., :3], ring_a))

    # A warm glow where the cards are dealt.
    glow = radial(W, H, fx, fy - 40 * k, 560 * k, 2.2)
    img = tex.over(img, tex.rgba(np.ones((H, W, 3)) * np.array([1.0, 0.62, 0.24]), glow * 0.55))

    # The fan: five cards around a point below the screen.
    fire = (1.0, 0.42, 0.10)
    frost = (0.30, 0.62, 1.0)
    nature = (0.36, 0.86, 0.30)
    arcane = (0.72, 0.42, 1.0)
    shadow = (0.62, 0.28, 0.85)
    px, py = fx, fy + 700 * k
    fan = [(-30, card_front("frost", frost)), (-15, card_front("fire", fire)), (15, card_front("nature", nature)),
           (30, card_front("arcane", arcane))]
    width = 250 * k
    for angle, card in fan:
        a = math.radians(angle)
        cx, cy = px + math.sin(a) * 740 * k, py - math.cos(a) * 740 * k
        place(img, card, cx, cy, width, -angle)
    # The middle card is face down, lifted and a little larger, with a bright rim.
    rim = radial(W, H, fx, fy - 70 * k, 330 * k, 2.6)
    img = tex.over(img, tex.rgba(np.ones((H, W, 3)) * np.array([1.0, 0.86, 0.52]), rim * 0.55))
    place(img, card_back(), fx, fy - 70 * k, int(width * 1.12), 0)
    # One more card, flying in from the right.
    place(img, card_front("shadow", shadow), fx + 520 * k, fy - 250 * k, int(width * 0.72), -22, shadow=0.45)

    # Embers and out-of-focus sparks.
    sparks = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sparks)
    for _ in range(260):
        ang = RNG.uniform(0, 2 * math.pi)
        dist = abs(RNG.normal(0, 460)) * k
        x, y = fx + math.cos(ang) * dist * 1.4, fy + math.sin(ang) * dist * 0.9
        rr = RNG.uniform(1.0, 3.6) * k
        col = (255, int(RNG.uniform(150, 225)), int(RNG.uniform(60, 120)), int(RNG.uniform(120, 255)))
        sd.ellipse([x - rr, y - rr, x + rr, y + rr], fill=col)
    halo = sparks.filter(ImageFilter.GaussianBlur(5 * k))
    img = tex.over(img, halo)
    img = tex.over(img, sparks.filter(ImageFilter.GaussianBlur(0.6 * k)))
    bokeh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bokeh)
    for _ in range(26):
        x, y = RNG.uniform(0.15, 1.0) * W, RNG.uniform(0, 1) * H
        rr = RNG.uniform(14, 46) * k
        bd.ellipse([x - rr, y - rr, x + rr, y + rr], fill=(255, 190, 110, int(RNG.uniform(18, 46))))
    img = tex.over(img, bokeh.filter(ImageFilter.GaussianBlur(6 * k)))

    # Vignette.
    v = np.sqrt(((xx - W / 2) / (W * 0.62)) ** 2 + ((yy - H / 2) / (H * 0.62)) ** 2)
    img = tex.over(img, tex.rgba(np.zeros((H, W, 3)), np.clip(v - 0.45, 0, 1) * 1.15))
    return img.resize((1536, 1024), Image.LANCZOS).convert("RGB")


# ---------------------------------------------------------------------------
# Icon
# ---------------------------------------------------------------------------

def icon():
    """Two cards: the face-down Wild Card behind, a fire card in front. No glow, so the
    icon sits cleanly on light and dark taskbars alike."""
    S = 1024 * 2
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    place(img, card_back(), S * 0.38, S * 0.47, int(S * 0.54), 14, shadow=0.35)
    place(img, card_front("fire", (1.0, 0.42, 0.10)), S * 0.61, S * 0.53, int(S * 0.54), -9, shadow=0.35)
    return img.resize((1024, 1024), Image.LANCZOS)


def main():
    os.makedirs(OUT, exist_ok=True)
    bg = background()
    bg.save(os.path.join(OUT, "background.jpg"), quality=90, optimize=True)
    print("  background.jpg", bg.size)
    ic = icon()
    ic.save(os.path.join(OUT, "icon.png"), optimize=True)
    ic.save(os.path.join(OUT, "icon.ico"), sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print("  icon.png / icon.ico")


if __name__ == "__main__":
    main()

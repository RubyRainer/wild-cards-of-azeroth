"""Draws the Wild Cards addon's own UI art (dark stone and gold) as TGA files.

    python tools/build-wildcards-textures.py

Writes Interface/AddOns/WildCards/Textures/*.tga: the card front, back and
glow, the shine that sweeps over rare cards, the screen vignette, dividers,
ribbons, frames and the panel background. Everything is drawn here from
shapes and noise (no game files), so the output is ours to ship.

The game reads 32-bit uncompressed TGA with power-of-two sizes; cards are
drawn in the top 256x390 of a 256x512 canvas and the addon crops with
SetTexCoord(0, 1, 0, CARD_V).
"""

import math
import os
import struct

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Interface", "AddOns", "WildCards", "Textures")
SS = 4  # supersampling for smooth edges

CARD_W, CARD_H = 256, 390   # inside a 256x512 canvas: CARD_V = 390/512
RNG = np.random.default_rng(1337)


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

def save_tga(image, name):
    """32-bit uncompressed TGA, origin bottom left (descriptor 0x08), as the client reads."""
    image = image.convert("RGBA")
    w, h = image.size
    assert w & (w - 1) == 0 and h & (h - 1) == 0, f"{name}: {w}x{h} is not a power of two"
    data = np.asarray(image, dtype=np.uint8)[::-1, :, [2, 1, 0, 3]]  # bottom-up BGRA
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x08)
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), "wb") as f:
        f.write(header)
        f.write(data.tobytes())
    print(f"  {name} {w}x{h}")


# ---------------------------------------------------------------------------
# Helpers (work at SS x size, then shrink)
# ---------------------------------------------------------------------------

def rrect_mask(w, h, box, radius, blur=0.0):
    """An 'L' mask of a rounded rectangle box=(x0,y0,x1,y1) in final pixels."""
    m = Image.new("L", (w * SS, h * SS), 0)
    d = ImageDraw.Draw(m)
    x0, y0, x1, y1 = [v * SS for v in box]
    d.rounded_rectangle((x0, y0, x1, y1), radius=radius * SS, fill=255)
    if blur:
        m = m.filter(ImageFilter.GaussianBlur(blur * SS))
    return m


def shrink(img, w, h):
    return img.resize((w, h), Image.LANCZOS)


def arr(mask):
    return np.asarray(mask, dtype=np.float32) / 255.0


def vgrad(h, w, stops):
    """A vertical gradient (h, w, 3) through [(t, (r,g,b)), ...]."""
    t = np.linspace(0, 1, h)[:, None]
    out = np.zeros((h, w, 3), np.float32)
    ts = [s[0] for s in stops]
    for c in range(3):
        vals = [s[1][c] for s in stops]
        out[:, :, c] = np.interp(t, ts, vals)
    return out


def rgba(rgb, alpha):
    a = np.clip(alpha, 0, 1)[..., None]
    return Image.fromarray((np.concatenate([np.clip(rgb, 0, 1), a], axis=2) * 255).astype(np.uint8), "RGBA")


def over(bottom, top):
    return Image.alpha_composite(bottom, top)


GOLD = [(0.0, (1.00, 0.94, 0.70)), (0.25, (0.93, 0.74, 0.32)), (0.55, (0.72, 0.50, 0.16)),
        (0.80, (0.92, 0.72, 0.30)), (1.0, (0.50, 0.32, 0.08))]


def gold_band(w, h, outer, inner, radius_o, radius_i, light=0.55):
    """A beveled gold ring between two rounded rectangles, as RGBA at SS scale."""
    W, H = w * SS, h * SS
    ring = ImageChops.subtract(rrect_mask(w, h, outer, radius_o), rrect_mask(w, h, inner, radius_i))
    a = arr(ring)
    soft = arr(ring.filter(ImageFilter.GaussianBlur(1.2 * SS)))
    # Emboss: light from the top left.
    shift = int(1.0 * SS)
    lit = np.roll(np.roll(soft, shift, 0), shift, 1) - np.roll(np.roll(soft, -shift, 0), -shift, 1)
    base = vgrad(H, W, GOLD)
    sheen = 0.08 * np.sin(np.linspace(0, 9 * math.pi, W))[None, :, None]
    col = base * (1.0 + light * lit[..., None]) + sheen
    return rgba(col, a)


def noise(h, w, scale=1.0, blur=1.0):
    n = RNG.normal(0, 1, (h // 2 + 1, w // 2 + 1)).astype(np.float32)
    img = Image.fromarray(((n * 0.18 + 0.5).clip(0, 1) * 255).astype(np.uint8), "L").resize((w, h), Image.BICUBIC)
    if blur:
        img = img.filter(ImageFilter.GaussianBlur(blur))
    return (arr(img) - 0.5) * scale


def diamond(draw, cx, cy, r, fill):
    draw.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)], fill=fill)


# ---------------------------------------------------------------------------
# Cards
# ---------------------------------------------------------------------------

FRAME = (3, 3, CARD_W - 3, CARD_H - 3)
INNER = (12, 12, CARD_W - 12, CARD_H - 12)


def card_field(top, bottom, grain=0.06):
    """The dark field inside the frame, RGBA at SS scale, canvas 256x512."""
    W, H = 256 * SS, 512 * SS
    mask = arr(rrect_mask(256, 512, INNER, 10))
    col = vgrad(H, W, [(0.0, top), (CARD_H / 512, bottom), (1.0, bottom)])
    # Vignette towards the frame.
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx, cy = W / 2, CARD_H * SS / 2
    d = np.sqrt(((xx - cx) / (W * 0.62)) ** 2 + ((yy - cy) / (CARD_H * SS * 0.62)) ** 2)
    col *= (1.0 - 0.55 * np.clip(d - 0.35, 0, 1))[..., None]
    col += noise(H, W, grain, blur=SS * 0.6)[..., None]
    return rgba(col, mask)


def filigree(draw, scale_box, color, size=1.0):
    """Gold corner ornaments inside the frame: an L of two lines and a diamond."""
    x0, y0, x1, y1 = [v * SS for v in scale_box]
    L = 26 * SS * size
    t = max(1, int(1.6 * SS))
    for (cx, cy, sx, sy) in ((x0, y0, 1, 1), (x1, y0, -1, 1), (x0, y1, 1, -1), (x1, y1, -1, -1)):
        draw.line([(cx, cy + sy * L), (cx, cy), (cx + sx * L, cy)], fill=color, width=t)
        diamond(draw, cx + sx * 7 * SS, cy + sy * 7 * SS, 4.5 * SS, color)
        draw.line([(cx + sx * 12 * SS, cy + sy * 3 * SS), (cx + sx * L * 0.8, cy + sy * 3 * SS)], fill=color, width=max(1, t // 2))
        draw.line([(cx + sx * 3 * SS, cy + sy * 12 * SS), (cx + sx * 3 * SS, cy + sy * L * 0.8)], fill=color, width=max(1, t // 2))


def card_front():
    W, H = 256 * SS, 512 * SS
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    img = over(img, card_field((0.20, 0.15, 0.11), (0.05, 0.04, 0.035)))
    # A recess behind the icon and a band behind the name.
    recess = rrect_mask(256, 512, (78, 46, 178, 146), 10, blur=2.0)
    img = over(img, rgba(np.zeros((H, W, 3)), arr(recess) * 0.55))
    deco = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(deco)
    filigree(d, (20, 20, CARD_W - 20, CARD_H - 20), (214, 170, 80, 200))
    # Thin inner gold line.
    d.rounded_rectangle([v * SS for v in (15, 15, CARD_W - 15, CARD_H - 15)], radius=8 * SS, outline=(150, 110, 45, 170), width=max(1, int(1.2 * SS)))
    img = over(img, deco)
    img = over(img, gold_band(256, 512, FRAME, INNER, 16, 10))
    return shrink(img, 256, 512)


def card_back():
    W, H = 256 * SS, 512 * SS
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    img = over(img, card_field((0.22, 0.06, 0.07), (0.07, 0.02, 0.03), grain=0.05))
    field = arr(rrect_mask(256, 512, INNER, 10))
    # Gold diamond lattice.
    lattice = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(lattice)
    step = 22 * SS
    for k in range(-30, 40):
        x = k * step
        d.line([(x, 0), (x + H * 0.6, H)], fill=110, width=max(1, int(1.0 * SS)))
        d.line([(x, 0), (x - H * 0.6, H)], fill=110, width=max(1, int(1.0 * SS)))
    lat = arr(lattice) * field
    img = over(img, rgba(np.ones((H, W, 3)) * np.array([0.85, 0.64, 0.30]), lat * 0.45))
    # Central emblem: a ring and an eight-point star.
    emblem = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    e = ImageDraw.Draw(emblem)
    cx, cy = 128 * SS, CARD_H / 2 * SS
    e.ellipse([cx - 62 * SS, cy - 62 * SS, cx + 62 * SS, cy + 62 * SS], fill=(40, 10, 12, 255))
    e.ellipse([cx - 62 * SS, cy - 62 * SS, cx + 62 * SS, cy + 62 * SS], outline=(220, 176, 84, 255), width=int(3 * SS))
    e.ellipse([cx - 54 * SS, cy - 54 * SS, cx + 54 * SS, cy + 54 * SS], outline=(150, 108, 44, 255), width=int(1.4 * SS))
    pts = []
    for i in range(16):
        r = (48 if i % 2 == 0 else 17) * SS
        if i % 4 == 2:
            r = 32 * SS
        ang = -math.pi / 2 + i * math.pi / 8
        pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    e.polygon(pts, fill=(232, 188, 92, 255))
    e.ellipse([cx - 9 * SS, cy - 9 * SS, cx + 9 * SS, cy + 9 * SS], fill=(120, 20, 24, 255), outline=(250, 220, 140, 255), width=int(1.5 * SS))
    img = over(img, emblem)
    deco = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    filigree(ImageDraw.Draw(deco), (20, 20, CARD_W - 20, CARD_H - 20), (214, 170, 80, 220), size=1.2)
    img = over(img, deco)
    img = over(img, gold_band(256, 512, FRAME, INNER, 16, 10))
    return shrink(img, 256, 512)


def card_glow():
    """White glow around the card's outline; the card sits in the middle 70%."""
    W, H = 256, 512
    # The card box scaled into the canvas: glow canvas maps to card * (1/0.7).
    m = rrect_mask(W, H, (40, 40 * 512 / 390 * 0.75, W - 40, (CARD_H - 40 * 512 / 390 * 0.75) * 1.0), 26)
    # Keep it simple: a rounded rect in the canvas centre, blurred wide.
    m = rrect_mask(W, H, (38, 58, W - 38, 332), 24, blur=14)
    a = arr(m)
    a = np.clip(a * 1.25, 0, 1) ** 1.4
    img = rgba(np.ones((H * SS, W * SS, 3)), a)
    return shrink(img, W, H)


def card_tint():
    """A white wash for the inside top of the card, tinted with the rarity colour."""
    W, H = 256 * SS, 512 * SS
    mask = arr(rrect_mask(256, 512, INNER, 10))
    t = np.linspace(0, 1, H)[:, None] * np.ones((1, W))
    fall = np.clip(1.0 - t / (0.42 * CARD_H / 512), 0, 1) ** 1.6
    return shrink(rgba(np.ones((H, W, 3)), mask * fall * 0.85), 256, 512)


def card_flash():
    """The card's shape in white, for the pick flash."""
    W, H = 256 * SS, 512 * SS
    return shrink(rgba(np.ones((H, W, 3)), arr(rrect_mask(256, 512, FRAME, 16))), 256, 512)


def shine():
    """A diagonal light band in the middle of a 512x512 sheet; the addon slides a
    half-width window over it so the band crosses the card."""
    W, H = 512, 512
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d = (xx - W / 2) + (yy - H / 2) * 0.35
    a = np.exp(-(d / 26.0) ** 2) * 0.75 + np.exp(-(d / 70.0) ** 2) * 0.25
    return rgba(np.ones((H, W, 3)), a)


# ---------------------------------------------------------------------------
# Screen and panel pieces
# ---------------------------------------------------------------------------

def vignette():
    W = H = 256
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2)
    a = np.clip((d - 0.25) / 0.95, 0, 1) ** 1.3
    return rgba(np.zeros((H, W, 3)), 0.25 + 0.75 * a)


def divider():
    W, H = 256, 16
    img = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cy = H * SS / 2
    for x in range(W * SS):
        t = abs(x - W * SS / 2) / (W * SS / 2)
        a = int(255 * max(0, 1 - t) ** 0.8)
        d.line([(x, cy - 0.7 * SS), (x, cy + 0.7 * SS)], fill=(230, 186, 90, a))
    diamond(d, W * SS / 2, cy, 5.5 * SS, (245, 205, 110, 255))
    diamond(d, W * SS / 2, cy, 2.5 * SS, (120, 80, 25, 255))
    return shrink(img, W, H)


def ribbon():
    """A banner with notched ends, white so the addon can tint it."""
    W, H = 256, 64
    img = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    s = SS
    body = [(30 * s, 14 * s), (226 * s, 14 * s), (244 * s, 32 * s), (226 * s, 50 * s), (30 * s, 50 * s), (12 * s, 32 * s)]
    d.polygon(body, fill=(255, 255, 255, 235))
    a = arr(img.split()[3])
    shade = vgrad(H * SS, W * SS, [(0, (1.0, 1.0, 1.0)), (0.5, (0.86, 0.86, 0.86)), (1, (0.62, 0.62, 0.62))])
    out = rgba(shade, a)
    edge = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
    ImageDraw.Draw(edge).polygon(body, outline=(255, 255, 255, 255), width=int(1.5 * s))
    out = over(out, edge)
    return shrink(out, W, H)


def icon_frame():
    """A beveled gold square frame for a 64px icon (the icon sits in the middle 64 of 80)."""
    W = H = 128
    s = 128 / 80
    outer = (2 * s, 2 * s, 78 * s, 78 * s)
    inner = (9 * s, 9 * s, 71 * s, 71 * s)
    img = gold_band(W, H, outer, inner, 6 * s, 2 * s, light=0.7)
    return shrink(img, W, H)


def number_badge():
    W = H = 64
    img = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
    img = over(img, gold_band(W, H, (4, 4, 60, 60), (10, 10, 54, 54), 28, 22, light=0.7))
    d = ImageDraw.Draw(img)
    d.ellipse([10 * SS, 10 * SS, 54 * SS, 54 * SS], fill=(22, 16, 12, 245))
    return shrink(img, W, H)


def title_banner():
    """The pick screen's title plate: dark with gold edges and pointed ends."""
    W, H = 512, 128
    s = SS
    img = Image.new("RGBA", (W * s, H * s), (0, 0, 0, 0))
    shape = [(60 * s, 24 * s), (452 * s, 24 * s), (500 * s, 64 * s), (452 * s, 104 * s), (60 * s, 104 * s), (12 * s, 64 * s)]
    m = Image.new("L", (W * s, H * s), 0)
    ImageDraw.Draw(m).polygon(shape, fill=255)
    a = arr(m)
    col = vgrad(H * s, W * s, [(0, (0.17, 0.12, 0.09)), (0.5, (0.09, 0.06, 0.05)), (1, (0.04, 0.03, 0.02))])
    col += noise(H * s, W * s, 0.05, blur=s)[..., None]
    img = over(img, rgba(col, a * 0.94))
    edge = Image.new("L", (W * s, H * s), 0)
    ImageDraw.Draw(edge).polygon(shape, outline=255, width=int(3 * s))
    inner = [(66 * s, 31 * s), (448 * s, 31 * s), (490 * s, 64 * s), (448 * s, 97 * s), (66 * s, 97 * s), (22 * s, 64 * s)]
    ImageDraw.Draw(edge).polygon(inner, outline=150, width=int(1.2 * s))
    gold = vgrad(H * s, W * s, GOLD)
    img = over(img, rgba(gold, arr(edge)))
    d = ImageDraw.Draw(img)
    for x in (12 * s, 500 * s):
        diamond(d, x, 64 * s, 7 * s, (245, 205, 110, 255))
    return shrink(img, W, H)


def panel_bg():
    """Tileable dark stone for windows."""
    W = H = 256
    n = np.zeros((H, W), np.float32)
    for octave, amp in ((8, 0.5), (16, 0.3), (32, 0.15), (64, 0.08)):
        g = RNG.normal(0, 1, (octave, octave)).astype(np.float32)
        g = np.tile(g, (3, 3))
        img = Image.fromarray(((g * 0.25 + 0.5).clip(0, 1) * 255).astype(np.uint8), "L")
        img = img.resize((W * 3, H * 3), Image.BICUBIC).crop((W, H, 2 * W, 2 * H))
        n += (arr(img) - 0.5) * amp
    base = np.array([0.085, 0.07, 0.06], np.float32)
    col = base[None, None, :] * (1 + 1.6 * n[..., None])
    col += np.array([0.02, 0.012, 0.0])[None, None, :] * n[..., None]
    return rgba(col, np.ones((H, W)))


def header_plate():
    """A window's title plate."""
    W, H = 512, 64
    s = SS
    img = Image.new("RGBA", (W * s, H * s), (0, 0, 0, 0))
    shape = (40, 8, 472, 56)
    m = rrect_mask(W, H, shape, 10)
    col = vgrad(H * s, W * s, [(0, (0.20, 0.14, 0.10)), (1, (0.07, 0.05, 0.04))])
    img = over(img, rgba(col, arr(m)))
    img = over(img, gold_band(W, H, shape, (44, 12, 468, 52), 10, 7, light=0.6))
    d = ImageDraw.Draw(img)
    for x in (40, 472):
        diamond(d, x * s, 32 * s, 9 * s, (240, 198, 100, 255))
        diamond(d, x * s, 32 * s, 4 * s, (110, 70, 20, 255))
    return shrink(img, W, H)


def gold_border():
    """A 9-slice-able thin gold edge (backdrop edgeFile, 128x16 strip of 8 parts)."""
    # The 1.12 backdrop edge file is 8 tiles of 16x16 in a row:
    # left, right, top, bottom, top-left, top-right, bottom-left, bottom-right.
    T = 16
    W, H = T * 8, T
    s = SS
    tiles = []
    for kind in ("L", "R", "T", "B", "TL", "TR", "BL", "BR"):
        tile = Image.new("RGBA", (T * s, T * s), (0, 0, 0, 0))
        d = ImageDraw.Draw(tile)
        g1, g2 = (232, 190, 96, 255), (120, 82, 30, 255)
        w1 = int(2.2 * s)
        o = int(3 * s)
        if kind in ("L", "R"):
            x = o if kind == "L" else T * s - o - w1
            d.rectangle([x, 0, x + w1, T * s], fill=g1)
            d.rectangle([x + (w1 + s if kind == "L" else -s - 1), 0, x + (w1 + s if kind == "L" else -s - 1) + s // 2, T * s], fill=g2)
        elif kind in ("T", "B"):
            y = o if kind == "T" else T * s - o - w1
            d.rectangle([0, y, T * s, y + w1], fill=g1)
            d.rectangle([0, y + (w1 + s if kind == "T" else -s - 1), T * s, y + (w1 + s if kind == "T" else -s - 1) + s // 2], fill=g2)
        else:
            cx = o if "L" in kind else T * s - o - w1
            cy = o if "T" in kind else T * s - o - w1
            x0, x1 = (cx, T * s) if "L" in kind else (0, cx + w1)
            y0, y1 = (cy, T * s) if "T" in kind else (0, cy + w1)
            d.rectangle([x0, cy, x1, cy + w1], fill=g1)
            d.rectangle([cx, y0, cx + w1, y1], fill=g1)
            diamond(d, cx + w1 / 2, cy + w1 / 2, 3.2 * s, (250, 214, 120, 255))
        tiles.append(tile)
    strip = Image.new("RGBA", (W * s, H * s), (0, 0, 0, 0))
    for i, tile in enumerate(tiles):
        strip.paste(tile, (i * T * s, 0))
    return shrink(strip, W, H)


def bar_texture():
    """A status bar fill with a soft top highlight (tinted by the addon)."""
    W, H = 256, 32
    col = vgrad(H, W, [(0, (1.0, 1.0, 1.0)), (0.35, (0.92, 0.92, 0.92)), (0.55, (0.70, 0.70, 0.70)), (1, (0.55, 0.55, 0.55))])
    return rgba(col, np.ones((H, W)))


def soft_circle():
    W = H = 64
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.sqrt((xx - W / 2 + 0.5) ** 2 + (yy - H / 2 + 0.5) ** 2) / (W / 2)
    return rgba(np.ones((H, W, 3)), np.clip(1 - d, 0, 1) ** 2)


def quest_pointer():
    """The quest helper's pointer: a faceted gold diamond pointing up. The addon turns it
    with SetTexCoord, showing the square of the texture that fits in the circle of radius
    22 about the centre whichever way it points, so the diamond stays inside that circle."""
    W = H = 64
    S = SS
    tip, right, bottom, left, mid = (32, 12), (42, 35), (32, 50), (22, 35), (32, 35)
    pts = lambda *ps: [(x * S, y * S) for x, y in ps]
    shadow = Image.new("L", (W * S, H * S), 0)
    ImageDraw.Draw(shadow).polygon(pts(tip, right, bottom, left), fill=200)
    shadow = shadow.filter(ImageFilter.GaussianBlur(1.8 * S))
    img = rgba(np.zeros((H * S, W * S, 3)), arr(shadow) * 0.8)
    d = ImageDraw.Draw(img)
    d.polygon(pts((32, 10), (44, 35), (32, 52), (20, 35)), fill=(46, 30, 8, 255))   # dark rim
    d.polygon(pts(tip, mid, left), fill=(255, 236, 160, 255))
    d.polygon(pts(tip, right, mid), fill=(222, 166, 62, 255))
    d.polygon(pts(left, mid, bottom), fill=(204, 148, 52, 255))
    d.polygon(pts(mid, right, bottom), fill=(140, 92, 26, 255))
    d.line(pts(tip, mid), fill=(255, 248, 214, 255), width=S)
    return shrink(img, W, H)


def rays():
    """Light rays behind a legendary card (tinted, additive)."""
    W = H = 256
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    ang = np.arctan2(yy - H / 2, xx - W / 2)
    r = np.sqrt((xx - W / 2) ** 2 + (yy - H / 2) ** 2) / (W / 2)
    beams = (0.5 + 0.5 * np.cos(ang * 14)) ** 6
    a = beams * np.clip(1 - r, 0, 1) ** 1.5 + 0.35 * np.clip(1 - r * 1.4, 0, 1) ** 2
    return rgba(np.ones((H, W, 3)), np.clip(a, 0, 1))


def main():
    print("Wild Cards textures ->", OUT)
    save_tga(card_front(), "CardFront.tga")
    save_tga(card_back(), "CardBack.tga")
    save_tga(card_glow(), "CardGlow.tga")
    save_tga(card_tint(), "CardTint.tga")
    save_tga(card_flash(), "CardFlash.tga")
    save_tga(shine(), "Shine.tga")
    save_tga(vignette(), "Vignette.tga")
    save_tga(divider(), "Divider.tga")
    save_tga(ribbon(), "Ribbon.tga")
    save_tga(icon_frame(), "IconFrame.tga")
    save_tga(number_badge(), "NumberBadge.tga")
    save_tga(title_banner(), "TitleBanner.tga")
    save_tga(panel_bg(), "PanelBg.tga")
    save_tga(header_plate(), "HeaderPlate.tga")
    save_tga(gold_border(), "GoldBorder.tga")
    save_tga(bar_texture(), "Bar.tga")
    save_tga(soft_circle(), "SoftCircle.tga")
    save_tga(rays(), "Rays.tga")
    save_tga(quest_pointer(), "QuestPointer.tga")


if __name__ == "__main__":
    main()

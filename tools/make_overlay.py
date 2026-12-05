"""Ritar blixtbågen som visas runt karaktären vid 5 Maelstrom: Farseer/Media/MWOverlay.tga.

Bilden är vänstra sidan (bågen buktar bort från karaktären); spelet speglar den på högra sidan.
Kör:  python tools/make_overlay.py   (kräver Pillow och numpy)
"""
import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H = 256, 512          # filens storlek (tvåpotenser)
SS = 2                   # ritas i dubbel storlek och krymps (mjuka kanter)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Farseer", "Media", "MWOverlay.tga")

GLOW = np.array([60, 130, 255], dtype=np.float32)     # yttre sken
MID = np.array([140, 200, 255], dtype=np.float32)     # inre sken
CORE = np.array([245, 250, 255], dtype=np.float32)    # blixtens kärna


def arc(t):
    """Bågens mittlinje, t = 0 (toppen) .. 1 (botten): en parentes som buktar åt vänster."""
    y = 0.06 + 0.88 * t
    x = 0.80 - 0.46 * math.sin(math.pi * t)
    return x * W * SS, y * H * SS


def jagged(a, b, rough, rng, depth=6):
    """Mittpunktsförskjutning: en taggig linje mellan a och b."""
    pts = [a, b]
    for _ in range(depth):
        out = [pts[0]]
        for p, q in zip(pts, pts[1:]):
            dx, dy = q[0] - p[0], q[1] - p[1]
            length = math.hypot(dx, dy) or 1.0
            off = rng.uniform(-rough, rough) * length
            out.append(((p[0] + q[0]) / 2 - dy / length * off, (p[1] + q[1]) / 2 + dx / length * off))
            out.append(q)
        pts = out
    return pts


def bolt(rng):
    """Huvudblixten längs bågen och några grenar. Ger [(punkter, bredd)]."""
    strokes = []
    anchors = [arc(i / 8) for i in range(9)]
    main = [anchors[0]]
    for p, q in zip(anchors, anchors[1:]):
        main.extend(jagged(p, q, 0.22, rng, depth=4)[1:])
    strokes.append((main, 7 * SS))
    # En tunnare tvilling som slingrar sig runt huvudblixten
    twin = [anchors[1]]
    for p, q in zip(anchors[1:-1], anchors[2:-1]):
        twin.extend(jagged(p, q, 0.34, rng, depth=4)[1:])
    strokes.append((twin, 3 * SS))
    # Grenar: mest utåt (vänster), ett par inåt
    for k in range(9):
        t = rng.uniform(0.10, 0.90)
        start = arc(t)
        out = rng.random() < 0.72
        ang = (math.pi if out else 0.0) + rng.uniform(-0.9, 0.9)
        length = rng.uniform(0.10, 0.20) * H * SS * (1.0 if out else 0.6)
        end = (start[0] + math.cos(ang) * length * 0.55, start[1] + math.sin(ang) * length)
        pts = jagged(start, end, 0.28, rng, depth=4)
        strokes.append((pts, 3 * SS))
        if k % 3 == 0:
            mid = pts[len(pts) // 2]
            tip = (mid[0] + rng.uniform(-0.08, 0.02) * W * SS, mid[1] + rng.uniform(-0.07, 0.07) * H * SS)
            strokes.append((jagged(mid, tip, 0.3, rng, depth=3), 1 * SS))
    return strokes


def layer(strokes, scale=1.0):
    img = Image.new("L", (W * SS, H * SS), 0)
    d = ImageDraw.Draw(img)
    for pts, width in strokes:
        d.line(pts, fill=255, width=max(1, int(round(width * scale))), joint="curve")
    return img


def blurred(img, radius, gain):
    a = np.asarray(img.filter(ImageFilter.GaussianBlur(radius * SS)), dtype=np.float32) / 255.0
    return np.clip(a * gain, 0.0, 1.0)


def main():
    rng = random.Random(408505)   # samma bild varje gång
    strokes = bolt(rng)
    lines = layer(strokes)
    core = blurred(layer(strokes, 0.6), 0.6, 1.6)
    mid = blurred(lines, 3.5, 2.2)
    glow = blurred(lines, 14, 2.6)
    # Tona ut mot bildens kanter så att inget sken kapas tvärt
    yy, xx = np.mgrid[0:H * SS, 0:W * SS].astype(np.float32)
    edge = np.minimum.reduce([xx, W * SS - 1 - xx, yy, H * SS - 1 - yy]) / (18.0 * SS)
    fade = np.clip(edge, 0.0, 1.0)
    w_glow, w_mid, w_core = glow * 0.7 * fade, mid * 0.9 * fade, core * fade
    alpha = np.clip(w_glow + w_mid + w_core, 0.0, 1.0)
    total = np.maximum(w_glow + w_mid + w_core, 1e-6)[..., None]
    rgb = (GLOW * w_glow[..., None] + MID * w_mid[..., None] + CORE * w_core[..., None]) / total
    rgba = np.dstack([np.clip(rgb, 0, 255), alpha * 255.0]).astype(np.uint8)
    img = Image.fromarray(rgba, "RGBA").resize((W, H), Image.LANCZOS)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    # Okomprimerad 32-bitars TGA (det spelet läser utan problem)
    img.save(OUT, compression=None)
    print(OUT)


if __name__ == "__main__":
    main()

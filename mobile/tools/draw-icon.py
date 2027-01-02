# RTS AI app icon: the website's mark (red ring, four gold diamonds, three cream bars, RTSAI-Web public/icon-512.png)
# redrawn full-bleed as shapes, so the stores get a sharp 1024 px square. Run from mobile/: python3 tools/draw-icon.py
# It writes assets/icon/ and every iOS and Android launcher size.
import math, sys
from PIL import Image, ImageDraw, ImageFilter
S = 4096  # supersampled, downscaled to 1024
BG_TOP, BG_BOT = (40, 43, 45), (18, 19, 20)
RED, GOLD, CREAM = (240, 85, 65), (231, 189, 115), (249, 240, 225)

def draw(scale_mark=1.0, bg=True, mark=True):
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    if bg:
        grad = Image.new("RGB", (1, S))
        for y in range(S):
            t = y / (S - 1); grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOT)))
        im.paste(grad.resize((S, S)), (0, 0))
        # a soft warm glow behind the mark
        glow = Image.new("L", (S, S), 0); ImageDraw.Draw(glow).ellipse((S*.18, S*.18, S*.82, S*.82), fill=60)
        glow = glow.filter(ImageFilter.GaussianBlur(S * .08))
        im = Image.composite(Image.new("RGBA", (S, S), (120, 50, 35, 255)), im, glow)
    if not mark: return im
    d = ImageDraw.Draw(im)
    c = S / 2; k = scale_mark
    R, w = S * .30 * k, S * .045 * k
    gap = 17  # degrees left open at each diamond
    for a in range(4):
        start = a * 90 + gap; end = a * 90 + 90 - gap
        d.arc((c - R, c - R, c + R, c + R), start, end, fill=RED, width=round(w))
    # round caps on the arc ends
    for a in range(4):
        for ang in (a * 90 + gap, a * 90 + 90 - gap):
            r = R - w / 2; x = c + r * math.cos(math.radians(ang)); y = c + r * math.sin(math.radians(ang))
            d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=RED)
    # four diamonds on the ring's axes
    L, H = S * .085 * k, S * .048 * k
    for ang in (0, 90, 180, 270):
        ux, uy = math.cos(math.radians(ang)), math.sin(math.radians(ang)); vx, vy = -uy, ux
        mid = R - w / 2
        cx, cy = c + ux * mid, c + uy * mid
        pts = [(cx + ux * L, cy + uy * L), (cx + vx * H, cy + vy * H), (cx - ux * L, cy - uy * L), (cx - vx * H, cy - vy * H)]
        d.polygon(pts, fill=GOLD)
    # three bars, the middle one tallest
    bw = S * .068 * k
    for dx, h in ((-1, .19), (0, .34), (1, .19)):
        x = c + dx * bw * 1.6; hh = S * h * k / 2
        d.rounded_rectangle((x - bw / 2, c - hh, x + bw / 2, c + hh), radius=bw / 2, fill=CREAM)
    return im

import json, os
os.makedirs("assets/icon", exist_ok=True)
icon = draw().convert("RGB").resize((1024, 1024), Image.LANCZOS)
icon.save("assets/icon/icon.png")
icon.resize((512, 512), Image.LANCZOS).save("assets/icon/play-store-512.png")
# Android adaptive icon: the mark inside the 66% safe zone on a transparent layer, over the plain background.
fg = draw(scale_mark=.72, bg=False).resize((1024, 1024), Image.LANCZOS); fg.save("assets/icon/adaptive-foreground.png")
bgl = draw(mark=False).convert("RGB").resize((1024, 1024), Image.LANCZOS); bgl.save("assets/icon/adaptive-background.png")

iconset = "ios/Runner/Assets.xcassets/AppIcon.appiconset/"
for image in json.load(open(iconset + "Contents.json"))["images"]:
    px = round(float(image["size"].split("x")[0]) * int(image["scale"][0]))
    icon.resize((px, px), Image.LANCZOS).save(iconset + image["filename"])
res = "android/app/src/main/res/"
for density, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    icon.resize((px, px), Image.LANCZOS).save(f"{res}mipmap-{density}/ic_launcher.png")
    layer = round(px * 108 / 48)
    fg.resize((layer, layer), Image.LANCZOS).save(f"{res}mipmap-{density}/ic_launcher_foreground.png")
    bgl.resize((layer, layer), Image.LANCZOS).save(f"{res}mipmap-{density}/ic_launcher_background.png")
os.makedirs(res + "mipmap-anydpi-v26", exist_ok=True)
open(res + "mipmap-anydpi-v26/ic_launcher.xml", "w").write(
    '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n</adaptive-icon>\n')

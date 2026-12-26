#!/usr/bin/env python3
"""App Store pictures and layers of the preview video. Colours live in style.json only.
media.py pictures CAPTURES OUT   four 2880x1800 pictures and overview.jpg
media.py layers OUT              background, mask and captions for video.sh
Needs Pillow (uvx --with pillow python media.py ...) and the system typeface of macOS."""
import json, os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont
here = os.path.dirname(os.path.abspath(__file__)); S = json.load(open(os.path.join(here, "style.json")))
def font(px):
    f = ImageFont.truetype(S["font"], px); f.set_variation_by_name(S["weight"]); return f

def wall(w, h, name="wall"):
    """The painted background, cut to the size of the picture; the hills at the bottom stay."""
    p = Image.open(os.path.join(here, S[name])).convert("RGB"); k = max(w / p.width, h / p.height)
    p = p.resize((round(p.width * k), round(p.height * k)), Image.LANCZOS); x = (p.width - w) // 2; return p.crop((x, p.height - h, x + w, p.height))

STRIP = 1400   # width of a strip, in pixels of the capture
CAPTIONS = json.load(open(os.path.join(here, "captions.json")))

def text(im, s, size, y):
    """One centred line, its letters a little closer, as in the headlines of the app."""
    f, gap = font(size), S["tracking"] * size; d = ImageDraw.Draw(im)
    x = (im.width - f.getlength(s) - gap * (len(s) - 1)) / 2
    for i, c in enumerate(s): d.text((x + f.getlength(s[:i]) + gap * i, y), c, font=f, fill=S["ink"], anchor="ls")

def rounded(size, r):
    m = Image.new("L", (size[0] * 3, size[1] * 3)); ImageDraw.Draw(m).rounded_rectangle((0, 0, size[0] * 3 - 1, size[1] * 3 - 1), r * 3, fill=255)
    return m.resize(size, Image.LANCZOS)

def shadow(im, box, r, k=1):
    x, y, w, h = box; m = Image.new("L", im.size); ImageDraw.Draw(m).rounded_rectangle((x, y + 14 * k, x + w, y + h + 14 * k), r, fill=int(255 * S["shadow"]))
    im.paste(Image.new("RGB", im.size, S["ink"]), (0, 0), m.filter(ImageFilter.GaussianBlur(26 * k)))

def screen(im, cap, box, r, k=1.5):
    x, y, w, h = box; shadow(im, box, r, k); im.paste(cap.resize((w, h), Image.LANCZOS), (x, y), rounded((w, h), r))

def label(im, s, y, size=60):
    f = font(size); ImageDraw.Draw(im).text((1440, y), s, font=f, fill=S["ink"], anchor="ms")

def pictures(src, out):
    """Two pictures of the menu bar in strips, two of the whole desktop. Strips are the right end of the real screen, larger."""
    os.makedirs(out, exist_ok=True); made = []; T = CAPTIONS["pictures"]
    cap = lambda n: Image.open(next(p for e in (".png", ".jpg") if os.path.exists(p := os.path.join(src, n + e)))).convert("RGB")
    def strips(title, rows, h, gap, top):
        im = wall(2880, 1800); text(im, title, 168, 214); w = 2400; k = w / STRIP
        for i, (name, words) in enumerate(rows):
            y = top + i * (h + gap); label(im, words, y - 34); c = cap(name); c = c.crop((c.width - STRIP, 0, c.width, round(h / k))); screen(im, c, (240, y, w, h), 34)
        return im
    made.append(strips(T[0], (("bar-all", "Before"), ("bar-tidy", "After one click")), 520, 150, 430))
    made.append(strips(T[1], (("bar-tidy", "Tidy"), ("bar-shown", "Click the arrow"), ("bar-all", "Option-click the arrow")), 300, 140, 430))
    for i, name in ((2, "set-general"), (3, "set-arrow")):
        im = wall(2880, 1800); text(im, T[i], 168, 214); screen(im, cap(name), (160, 300, 2560, 1440), 30); made.append(im)
    for i, im in enumerate(made, 1): im.save(os.path.join(out, f"hidden-appstore-{i}.png"), optimize=True)
    o = Image.new("RGB", (2 * 900 + 60, 2 * 562 + 60), "white")
    for i, im in enumerate(made): o.paste(im.resize((900, 562), Image.LANCZOS), (20 + (i % 2) * 920, 20 + (i // 2) * 582))
    o.save(os.path.join(out, "overview.jpg"), quality=90)

def layers(out):
    os.makedirs(out, exist_ok=True); im = wall(1920, 1080, "wall_video"); box = (144, 138, 1632, 918)
    shadow(im, box, 18); im.save(os.path.join(out, "bg.png")); rounded(box[2:], 18).save(os.path.join(out, "mask.png"))
    for i, s in enumerate(CAPTIONS["video"], 1):
        c = Image.new("RGBA", (1920, 138), S["ink"] + "00"); text(c, s, 84, 100); c.save(os.path.join(out, f"cap{i}.png"))

if sys.argv[1] == "pictures": pictures(*sys.argv[2:4])
else: layers(sys.argv[2])

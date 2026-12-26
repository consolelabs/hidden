#!/usr/bin/env python3
"""App Store pictures and layers of the preview video. Words live in captions.json, colours in style.json.
media.py pictures CAPTURES OUT   four 2880x1800 pictures and overview.jpg
media.py layers OUT              background, mask, headlines and labels for video.sh
Needs Pillow (uvx --with pillow python media.py ...) and the system typeface of macOS."""
import json, os, sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont
here = os.path.dirname(os.path.abspath(__file__)); S = json.load(open(os.path.join(here, "style.json"))); C = json.load(open(os.path.join(here, "captions.json")))
# Places in the captures, in pixels, measured on the icons. All bar captures have the icons at the same places.
BAR = 60; MID = 29; ARROW = 1973.5
SHOWN = (2025, 2181); HIDDEN = (1447, 1848); ALWAYS = (1187, 1335)   # timer to search; note to bolt; globe to shield
NEAR = (1415, 790); WIDE = (1155, 1050)   # crops: left edge, width

def font(px):
    f = ImageFont.truetype(S["font"], px); f.set_variation_by_name(S["weight"]); return f

def wall(w, h, name="wall"):
    """The painted background, cut to the size of the picture; the hills at the bottom stay."""
    p = Image.open(os.path.join(here, S[name])).convert("RGB"); k = max(w / p.width, h / p.height)
    p = p.resize((round(p.width * k), round(p.height * k)), Image.LANCZOS); x = (p.width - w) // 2; return p.crop((x, p.height - h, x + w, p.height))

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

class Notes:
    """Thin lines with round ends, rings, brackets and labels on a clear layer, drawn at twice the size."""
    def __init__(self, size, line, label):
        self.size, self.w, self.px = size, line, label; self.im = Image.new("RGBA", (size[0] * 2, size[1] * 2), S["ink"] + "00"); self.d = ImageDraw.Draw(self.im)
    def line(self, points, color="ink"):
        p = [(x * 2, y * 2) for x, y in points]; w = self.w * 2; self.d.line(p, fill=S[color], width=round(w), joint="curve")
        for x, y in p: self.d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=S[color])
    def ring(self, x, y, r): self.d.ellipse([v * 2 for v in (x - r, y - r, x + r, y + r)], outline=S["ink"], width=round(self.w * 2))
    def bracket(self, a, b, y, color, up=26): self.line([(a, y - up), (a, y), (b, y), (b, y - up)], color); m = (a + b) / 2; self.line([(m, y), (m, y + up)], color)
    def head(self, x, y, s=22): self.line([(x - s, y + s), (x, y), (x + s, y + s)])   # points up
    def label(self, x, y, s, anchor="ma"): self.d.text((x * 2, y * 2), s, font=font(self.px * 2), fill=S["ink"], anchor=anchor)
    def width(self, s): return font(self.px * 2).getlength(s) / 2
    def ghost(self, a, b, y0, y1, color):
        """A dashed outline: this group is here, but hidden now."""
        r = (y1 - y0) * .28; import math; p = []
        for cx, cy, t in ((b - r, y0 + r, -90), (b - r, y1 - r, 0), (a + r, y1 - r, 90), (a + r, y0 + r, 180)): p += [(cx + r * math.cos(math.radians(t + q)), cy + r * math.sin(math.radians(t + q))) for q in range(0, 91, 6)]
        p.append(p[0]); dash, gap = 4.3 * self.w, 3.4 * self.w; left, on = dash, True
        for (x0, y0), (x1, y1) in zip(p, p[1:]):
            d = math.hypot(x1 - x0, y1 - y0); at = 0
            while at < d - 1e-6:
                go = min(left, d - at); q0, q1 = at / d, (at + go) / d
                if on: self.line([(x0 + (x1 - x0) * q0, y0 + (y1 - y0) * q0), (x0 + (x1 - x0) * q1, y0 + (y1 - y0) * q1)], color)
                at += go; left -= go
                if left < 1e-6: on = not on; left = dash if on else gap
    def layer(self): return self.im.resize(self.size, Image.LANCZOS)
    def on(self, im): l = self.layer(); im.paste(l.convert("RGB"), (0, 0), l.getchannel("A"))

def tint(im, a, b, y0, y1, color):
    """A soft colour behind a group of icons. Each pixel keeps how dark it is against the sky, so the icons stay as captured."""
    box = tuple(round(v) for v in (a, y0, b, y1)); c = im.crop(box); sky = sorted(c.convert("L").resize((60, 12)).tobytes())[-120]
    soft = Image.new("RGB", c.size, S["soft"][color]); dark = c.convert("L").point(lambda v: min(255, round(v * 255 / (sky - 12))))
    im.paste(ImageChops.multiply(soft, Image.merge("RGB", (dark,) * 3)), box[:2], rounded(c.size, round((y1 - y0) * .28)))

class Bar:
    """The right part of the menu bar in a frame, larger than on the screen."""
    def __init__(self, im, cap, box, crop, r=34):
        self.x, self.y, w, h = box; self.left, cw = crop; self.k = w / cw; self.im = im; self.bottom = self.y + BAR * self.k
        self.right = self.x + w; screen(im, cap.crop((self.left, 0, self.left + cw, round(h / self.k))), box, r)
    def at(self, x): return self.x + (x - self.left) * self.k
    def place(self, g): p = 15; return self.at(g[0] - p), self.at(g[1] + p), self.y + 7 * self.k, self.y + 53 * self.k
    def group(self, g, color): tint(self.im, *self.place(g), color)
    def ghost(self, n, g, color): n.ghost(*self.place(g), color)
    def bracket(self, n, g, color, words, drop=30, under=58): y = self.bottom + drop; n.bracket(self.at(g[0] - 8), self.at(g[1] + 8), y, color); w = n.width(words) / 2 + 36; n.label(min(max(self.at(sum(g) / 2), self.x + w), self.right - w), y + under, words)
    def ring(self, n): n.ring(self.at(ARROW), self.y + MID * self.k, 24 * self.k); return self.at(ARROW), self.y + (MID + 24) * self.k

def pictures(src, out):
    os.makedirs(out, exist_ok=True); T = C["pictures"]; made = []
    cap = lambda n: Image.open(next(p for e in (".png", ".jpg") if os.path.exists(p := os.path.join(src, n + e)))).convert("RGB")
    def new(i): im = wall(2880, 1800); text(im, T[i]["title"], 168, 214); return im, Notes(im.size, 7, 78)
    def sub(im, s, y, x=1440): ImageDraw.Draw(im).text((x, y), s, font=font(72), fill=S["ink"], anchor="ms")
    # 1: one click
    im, n = new(0); t = T[0]; sub(im, t["before"], 354); b = Bar(im, cap("bar-shown"), (160, 392, 2560, 460), NEAR); b.group(HIDDEN, "hidden"); b.group(SHOWN, "shown"); b.bracket(n, HIDDEN, "hidden", t["hide"])
    x, y = b.ring(n); n.line([(x, y + 12), (x, b.bottom + 74)]); n.head(x, y + 12); n.label(x, b.bottom + 88, t["click"])
    sub(im, t["after"], 1004); b = Bar(im, cap("bar-tidy"), (160, 1042, 2560, 460), NEAR); b.group(SHOWN, "shown"); b.ghost(n, HIDDEN, "hidden"); b.bracket(n, SHOWN, "shown", t["stay"])
    x, y = b.ring(n); n.line([(x, y + 12), (x, b.bottom + 74)]); n.head(x, y + 12); n.label(x + 40, b.bottom + 88, t["again"], "ra"); n.on(im); made.append(im)
    # 2: the three groups
    im, n = new(1); t = T[1]
    for i, (name, g, color, words) in enumerate((("bar-tidy", SHOWN, "shown", t["shown"]), ("bar-shown", HIDDEN, "hidden", t["hidden"]), ("bar-all", ALWAYS, "always", t["always"]))):
        y0 = 400 + i * 470; b = Bar(im, cap(name), (160, y0, 2560, 320), WIDE); sub(im, t["rows"][i], y0 - 34, b.at(ARROW))
        for j, (h, c) in enumerate(((SHOWN, "shown"), (HIDDEN, "hidden"), (ALWAYS, "always"))): b.group(h, c) if j <= i else b.ghost(n, h, c)
        b.bracket(n, g, color, words, 22, 42)
        if i: x, y = b.ring(n)
    n.on(im); made.append(im)
    # 3: three ways
    im, n = new(2); t = T[2]; b = Bar(im, cap("bar-shown"), (160, 290, 2560, 450), NEAR); b.group(HIDDEN, "hidden"); b.group(SHOWN, "shown")
    x, y = b.ring(n); n.line([(x, y + 12), (x, b.bottom + 74)]); n.head(x, y + 12); n.label(x, b.bottom + 88, t["click"])
    c = cap("set-general").crop((404, 778, 1644, 1150)); k = 2560 / c.width; top = 806; screen(im, c, (160, top, 2560, round(c.height * k)), 34)
    for words, px, py in ((t["keys"], 1392, 813), (t["rest"], 1506, 954)):
        ex, ey = 160 + (px - 404) * k, top + (py - 778) * k; w = n.width(words); n.line([(ex - 130, ey), (ex - 14, ey)]); n.line([(ex - 36, ey - 22), (ex - 14, ey), (ex - 36, ey + 22)]); n.label(ex - 156, ey, words, "rm")
    n.on(im); made.append(im)
    # 4: the styles, and the chosen one in the bar
    im, n = new(3); t = T[3]; b = Bar(im, cap("bar-tidy"), (160, 290, 2560, 330), NEAR); b.group(SHOWN, "shown"); x, y = b.ring(n)
    c = cap("set-arrow").crop((384, 300, 1664, 802)); top = 700; screen(im, c, (160, top, 2560, 1004), 60)
    cx, cy = 620, top + (473 - 300) * 2; m = b.bottom + 70; n.line([(cx, cy - 4), (cx, m), (x, m), (x, y + 12)]); n.head(x, y + 12); n.label((cx + x) / 2, m - 28, t["pick"], "ms"); n.on(im); made.append(im)
    for i, im in enumerate(made, 1): im.save(os.path.join(out, f"hidden-appstore-{i}.png"), optimize=True)
    o = Image.new("RGB", (2 * 900 + 60, 2 * 562 + 60), "white")
    for i, im in enumerate(made): o.paste(im.resize((900, 562), Image.LANCZOS), (20 + (i % 2) * 920, 20 + (i // 2) * 582))
    o.save(os.path.join(out, "overview.jpg"), quality=90)

GROUPS = {"shown": SHOWN, "hidden": HIDDEN, "always": ALWAYS}; CROPS = {"near": NEAR, "wide": WIDE}; REST = 1700   # where the pointer rests
FRAME = (100, 240, 1720, 540)

def layers(out):
    """bg, mask, head1.. and note files; scenes.txt: clip, frames and crop; notes.txt: scene, file, start and end in seconds of the scene, place."""
    os.makedirs(out, exist_ok=True); im = wall(1920, 1080, "wall_video"); shadow(im, FRAME, 22); im.save(os.path.join(out, "bg.png")); rounded(FRAME[2:], 22).save(os.path.join(out, "mask.png"))
    scenes, notes = [], []
    for i, sc in enumerate(C["video"], 1):
        c = Image.new("RGBA", (1920, 200), S["ink"] + "00"); text(c, sc["title"], 104, 158); c.save(os.path.join(out, f"head{i}.png"))
        left, cw = CROPS[sc["crop"]]; k = FRAME[2] / cw; scenes.append(f"{sc['clip']} {sc['from']} {sc['to']} {left - 1152} {cw} {round(FRAME[3] / k)}")
        at = lambda x: FRAME[0] + (x - left) * k; low = FRAME[1] + BAR * k
        for j, t in enumerate(sc["notes"], 1):
            n = Notes((1920, 1080), 5, 76)
            if "ring" in t: x = at(ARROW if t["ring"] == "arrow" else REST); n.ring(x, FRAME[1] + MID * k, 25 * k)
            else: g = GROUPS[t["bracket"]]; x = at(sum(g) / 2); n.bracket(at(g[0] - 8), at(g[1] + 8), low + 24, t["bracket"], 18)
            w = n.width(t["words"]) / 2 + 28; n.label(min(max(x, FRAME[0] + w), FRAME[0] + FRAME[2] - w), low + 100, t["words"]); name = f"note{i}{j}.png"; l = n.layer(); x0, y0, x1, y1 = l.getbbox(); x0, y0 = x0 // 2 * 2, y0 // 2 * 2; l.crop((x0, y0, x1 + x1 % 2, y1 + y1 % 2)).save(os.path.join(out, name)); notes.append(f"{i} {name} {t['at'][0]} {t['at'][1]} {x0} {y0}")
    open(os.path.join(out, "scenes.txt"), "w").write("\n".join(scenes) + "\n"); open(os.path.join(out, "notes.txt"), "w").write("\n".join(notes) + "\n")

if __name__ == "__main__":
    if sys.argv[1] == "pictures": pictures(*sys.argv[2:4])
    else: layers(sys.argv[2])

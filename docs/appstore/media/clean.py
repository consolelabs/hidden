#!/usr/bin/env python3
"""clean.py FFMPEG RAW PLATE.png OUT NAME..: cut the right end of the screen out of the raw clips and take the recording marks of macOS out of the menu bar.
The purple mark moves with the icons, so it is found by its colour in each frame and filled from PLATE, a screenshot of the bar with the icons hidden.
Each group of icons gets its colour while its icons are on the screen, and a dashed outline while they are not. That is read from the pixels of each frame."""
import subprocess as sp, sys, shutil
import numpy as np
from PIL import Image
import media as m
ff, raw, plate, out = sys.argv[1:5]; W, H, X, B = 1408, 792, 1152, 60
P = np.asarray(Image.open(plate).convert("RGB"))[0:B, X:X + W]
DOT = slice(1130 * 2 - X, 1143 * 2 - X); LEFT = 975 * 2 - X   # the dot beside Control Center; the arrow starts at LEFT
def outline(g, color): n = m.Notes((W, B), 2.6, 10); n.ghost(g[0] - 15 - X, g[1] + 15 - X, 7, 53, color); return n.layer()
GROUPS = [(g, c, outline(g, c)) for c, g in m.GROUPS.items()]
def paint(f):
    im = Image.fromarray(f[:B])
    for g, c, line in GROUPS:
        a, b = g[0] - X, g[1] - X; edge = f[8:52, b - 18:b + 1].min(2) if c == "always" else f[8:52, a:a + 16].min(2)   # one icon the pointer never covers
        if (edge < 90).sum() > 40: m.tint(im, a - 15, b + 15, 7, 53, c)
        else: im.paste(line.convert("RGB"), (0, 0), line.getchannel("A"))
    f[:B] = np.asarray(im)
for n in sys.argv[5:]:
    r = sp.Popen([ff, "-loglevel", "error", "-i", f"{raw}/{n}.mp4", "-vf", f"crop={W}:{H}:{X}:0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=sp.PIPE)
    w = sp.Popen([ff, "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", "30", "-i", "-", "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-c:v", "libx264", "-preset", "fast", "-qp", "6", "-pix_fmt", "yuv444p", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv", f"{out}/{n}.mp4"], stdin=sp.PIPE)
    hits = 0
    while len(b := r.stdout.read(W * H * 3)) == W * H * 3:
        f = np.frombuffer(b, np.uint8).reshape(H, W, 3).copy(); c = f[:B, :LEFT].astype(int)
        cols = np.where(((c[..., 2] - c[..., 1] > 45) & (c[..., 2] - c[..., 0] > 40)).sum(0) > 3)[0]
        if len(cols): x0, x1 = max(0, cols[0] - 6), min(LEFT, cols[-1] + 7); f[:B, x0:x1] = P[:, x0:x1]; hits += 1
        f[:B, DOT] = P[:, DOT]; paint(f); w.stdin.write(f.tobytes())
    w.stdin.close(); w.wait(); r.wait(); shutil.copy(f"{raw}/{n}.mp4.log", f"{out}/{n}.mp4.log"); print(n, "mark in", hits, "frames")

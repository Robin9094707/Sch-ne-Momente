"""Zeichnet das App-Icon: drei gefächerte Fotoabzüge im Abendlicht."""
import sys
from PIL import Image, ImageDraw, ImageFilter
import numpy as np
S = 2048
def grad(a, b, w, h, d=(.4, 1)):
    y, x = np.mgrid[0:h, 0:w]; t = np.clip((x/w*d[0] + y/h*d[1]) / sum(d), 0, 1)[..., None]
    return Image.fromarray((np.array(a)*(1-t) + np.array(b)*t).astype("uint8"), "RGB")
bg = grad((58, 26, 72), (232, 118, 84), S, S).convert("RGBA")
glow = Image.new("RGBA", (S, S)); ImageDraw.Draw(glow).ellipse((500, 250, 1550, 1300), fill=(255, 200, 130, 110)); bg.alpha_composite(glow.filter(ImageFilter.GaussianBlur(220)))
def card(colors, sun):
    w, h = 900, 1060; c = Image.new("RGBA", (w, h)); d = ImageDraw.Draw(c); d.rounded_rectangle((0, 0, w-1, h-1), 80, fill=(255, 252, 246, 255))
    p = grad(*colors, w-110, h-230, (0, 1)).convert("RGBA"); e = ImageDraw.Draw(p, "RGBA")
    if sun:
        e.ellipse((235, 170, 555, 490), fill=(255, 240, 205, 255))
        e.polygon([(0, 640), (230, 430), (430, 610), (600, 470), (790, 650), (790, 830), (0, 830)], fill=(122, 52, 92, 255))
        e.polygon([(0, 740), (330, 590), (790, 760), (790, 830), (0, 830)], fill=(72, 28, 74, 255))
    m = Image.new("L", p.size); ImageDraw.Draw(m).rounded_rectangle((0, 0, p.size[0]-1, p.size[1]-1), 46, fill=255); c.paste(p, (55, 55), m); return c
for ang, dx, dy, col, sun in ((14, 235, 40, ((120, 170, 215), (70, 100, 170)), 0), (-13, -235, 40, ((250, 190, 150), (215, 100, 120)), 0), (0, 0, 0, ((255, 176, 98), (236, 98, 92)), 1)):
    r = card(col, sun).rotate(-ang, expand=True, resample=Image.BICUBIC); pos = ((S-r.width)//2+dx, (S-r.height)//2+dy)
    sh = Image.new("RGBA", (S, S)); sh.paste((40, 10, 40, 150), (pos[0], pos[1]+36), r.getchannel("A")); bg.alpha_composite(sh.filter(ImageFilter.GaussianBlur(38))); bg.alpha_composite(r, pos)
bg.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(sys.argv[1])

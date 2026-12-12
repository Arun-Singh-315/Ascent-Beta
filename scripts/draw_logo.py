"""Ascent "Sunrise A": a bold A (a peak) with the sun rising inside it,
its crossbar the horizon, on a dawn wash. Drawn at 4x and scaled down."""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 4  # supersample
N = 1024 * S

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def hexc(h):
    h = h.lstrip('#'); return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

SKY, MINT, PEACH = hexc('#BFDBFF'), hexc('#CDEFE3'), hexc('#FFD7BD')
BLUE, BLUE_L = hexc('#2F68C8'), hexc('#6F9BE6')
SUN_T, SUN_B = hexc('#FFC35C'), hexc('#FF9466')
WHITE = (255, 255, 255)

def background():
    bg = Image.new('RGB', (N, N))
    px = bg.load()
    step = 4
    d = ImageDraw.Draw(bg)
    for y in range(0, N, step):
        for x in range(0, N, step):
            t = (x + y) / (2 * N)  # diagonal top-left -> bottom-right
            c = lerp(SKY, MINT, t / 0.5) if t < 0.5 else lerp(MINT, PEACH, (t - 0.5) / 0.5)
            d.rectangle([x, y, x + step, y + step], fill=c)
    return bg

def mark(img, scale=1.0, cx=512, cy=560):
    """Draws the mark centred at (cx, cy) in 1024 units, scaled."""
    def P(x, y):
        return ((cx + (x - 512) * scale) * S, (cy + (y - 560) * scale) * S)
    w = lambda v: int(v * scale * S)
    # The sun, rising behind the summit.
    sun = Image.new('L', (N, N), 0)
    sd = ImageDraw.Draw(sun)
    r = 158
    (sx, sy) = P(650, 330)
    sd.ellipse([sx - w(r), sy - w(r), sx + w(r), sy + w(r)], fill=255)
    grad = Image.new('RGB', (N, N))
    gd = ImageDraw.Draw(grad)
    top, bot = sy - w(r), sy + w(r)
    for y in range(int(top), int(bot) + 1, 2):
        t = (y - top) / max(1, (bot - top))
        gd.line([(0, y), (N, y)], fill=lerp(SUN_T, SUN_B, t), width=2)
    img.paste(grad, (0, 0), sun)
    d = ImageDraw.Draw(img)
    def stroke(a, b, width, colour):
        d.line([P(*a), P(*b)], fill=colour, width=w(width))
        for (x, y) in (P(*a), P(*b)):
            d.ellipse([x - w(width) / 2, y - w(width) / 2, x + w(width) / 2, y + w(width) / 2], fill=colour)
    top = (470, 300)
    # A small first step, then the peak: the climb.
    stroke((210, 820), (330, 640), 96, BLUE_L)
    stroke((330, 820), top, 120, BLUE)
    stroke(top, (790, 820), 120, BLUE)

def build(out_icon, out_bg, out_fg, out_logo, preview):
    bg = background()
    icon = bg.copy(); mark(icon)
    icon = icon.resize((1024, 1024), Image.LANCZOS)
    icon.save(out_icon)
    bg.resize((1024, 1024), Image.LANCZOS).save(out_bg)
    fg = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    # Foreground: the mark only, smaller, for adaptive icons (safe zone).
    tmp = Image.new('RGB', (N, N), (0, 0, 0)); 
    layer = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    m = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    mk = bg.copy(); mark(mk, scale=0.66, cx=512, cy=540)
    # Mask = where the mark differs from the background.
    from PIL import ImageChops
    diff = ImageChops.difference(mk, bg).convert('L').point(lambda v: 255 if v > 6 else 0)
    diff = diff.filter(ImageFilter.MaxFilter(3))
    m.paste(mk, (0, 0), diff)
    m.resize((1024, 1024), Image.LANCZOS).save(out_fg)
    icon.resize((512, 512), Image.LANCZOS).save(out_logo)
    if preview:
        sizes = [512, 192, 96, 48]
        sheet = Image.new('RGB', (sum(sizes) + 50 * len(sizes), 560), (245, 245, 245))
        x = 20
        for s in sizes:
            ic = icon.resize((s, s), Image.LANCZOS)
            msk = Image.new('L', (s, s), 0)
            ImageDraw.Draw(msk).rounded_rectangle([0, 0, s, s], radius=int(s * 0.23), fill=255)
            sheet.paste(ic, (x, 20), msk); x += s + 40
        sheet.save(preview)

if __name__ == '__main__':
    build(*sys.argv[1:6])

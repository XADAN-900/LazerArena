"""Blacksite AR logosunu çizer (cairo) ve tüm Android boyutlarını üretir."""
import math, os, io
import cairocffi as cairo
from PIL import Image

S = 1024
ORANGE = (1.0, 0.65, 0.17)
HOT = (1.0, 0.36, 0.10)


def surf():
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
    return s, cairo.Context(s)


def to_pil(s):
    buf = io.BytesIO(); s.write_to_png(buf); buf.seek(0)
    return Image.open(buf).convert('RGBA')


def background():
    s, c = surf()
    g = cairo.LinearGradient(0, 0, S, S)
    g.add_color_stop_rgb(0, 0.04, 0.07, 0.11)
    g.add_color_stop_rgb(1, 0.10, 0.14, 0.18)
    c.set_source(g); c.paint()
    r = cairo.RadialGradient(S / 2, S / 2, 40, S / 2, S / 2, S * 0.62)
    r.add_color_stop_rgba(0, 1.0, 0.55, 0.1, 0.30)
    r.add_color_stop_rgba(1, 1.0, 0.55, 0.1, 0.0)
    c.set_source(r); c.paint()
    # ince tarama çizgileri
    c.set_source_rgba(1, 1, 1, 0.035); c.set_line_width(3)
    for i in range(-S, S * 2, 48):
        c.move_to(i, 0); c.line_to(i + S, S); c.stroke()
    return s


def reticle(c, col, glow=True, mono=False):
    cx = cy = S / 2
    R = S * 0.235

    def draw(width, alpha):
        c.set_source_rgba(col[0], col[1], col[2], alpha)
        c.set_line_cap(cairo.LINE_CAP_ROUND)
        c.set_line_width(width)
        # halka: 4 boşluklu yay
        gap = math.radians(16)
        for k in range(4):
            a0 = math.radians(90 * k) + gap
            a1 = math.radians(90 * (k + 1)) - gap
            c.new_path(); c.arc(cx, cy, R, a0, a1); c.stroke()
        # artı çizgileri
        for k in range(4):
            a = math.radians(90 * k)
            x0, y0 = cx + math.cos(a) * R * 0.38, cy + math.sin(a) * R * 0.38
            x1, y1 = cx + math.cos(a) * R * 1.32, cy + math.sin(a) * R * 1.32
            c.move_to(x0, y0); c.line_to(x1, y1); c.stroke()
        # AR vizör köşeleri
        L = S * 0.075; B = S * 0.285
        for sx in (-1, 1):
            for sy in (-1, 1):
                px, py = cx + sx * B, cy + sy * B
                c.move_to(px, py - sy * L); c.line_to(px, py); c.line_to(px - sx * L, py); c.stroke()

    if glow and not mono:
        for w, a in ((60, 0.06), (46, 0.09), (34, 0.14)):
            draw(w, a)
    draw(24, 1.0)
    # merkez nokta
    if mono:
        c.set_source_rgba(1, 1, 1, 1)
        c.arc(cx, cy, S * 0.045, 0, 2 * math.pi); c.fill()
    else:
        rg = cairo.RadialGradient(cx - 8, cy - 8, 2, cx, cy, S * 0.055)
        rg.add_color_stop_rgb(0, 1, 0.85, 0.6)
        rg.add_color_stop_rgb(0.35, *HOT)
        rg.add_color_stop_rgb(1, 0.75, 0.18, 0.05)
        c.set_source(rg); c.arc(cx, cy, S * 0.05, 0, 2 * math.pi); c.fill()


def foreground(mono=False):
    s, c = surf()
    reticle(c, (1, 1, 1) if mono else ORANGE, mono=mono)
    return s


def mask(img, kind):
    m = Image.new('L', img.size, 0)
    from PIL import ImageDraw
    d = ImageDraw.Draw(m)
    w = img.size[0]
    if kind == 'round':
        d.ellipse((0, 0, w - 1, w - 1), fill=255)
    else:
        d.rounded_rectangle((0, 0, w - 1, w - 1), radius=int(w * 0.22), fill=255)
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), m)
    return out


bg = to_pil(background())
fg = to_pil(foreground())
mono = to_pil(foreground(mono=True))
full = Image.alpha_composite(bg, fg)

base = 'tool/android_res'
sizes = {'mdpi': (48, 108), 'hdpi': (72, 162), 'xhdpi': (96, 216), 'xxhdpi': (144, 324), 'xxxhdpi': (192, 432)}
for d, (leg, ad) in sizes.items():
    p = f'{base}/mipmap-{d}'
    os.makedirs(p, exist_ok=True)
    bg.resize((ad, ad), Image.LANCZOS).save(f'{p}/ic_launcher_background.png')
    fg.resize((ad, ad), Image.LANCZOS).save(f'{p}/ic_launcher_foreground.png')
    mono.resize((ad, ad), Image.LANCZOS).save(f'{p}/ic_launcher_monochrome.png')
    mask(full, 'square').resize((leg, leg), Image.LANCZOS).save(f'{p}/ic_launcher.png')
    mask(full, 'round').resize((leg, leg), Image.LANCZOS).save(f'{p}/ic_launcher_round.png')
mask(full, 'round').resize((512, 512), Image.LANCZOS).save('assets/images/icon.png')
full.convert('RGB').save('/tmp/icon_preview.png')
print('ok')

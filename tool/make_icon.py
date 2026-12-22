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
    c.set_source_rgb(0.045, 0.05, 0.055); c.paint()
    r = cairo.RadialGradient(S / 2, S / 2, 60, S / 2, S / 2, S * 0.75)
    r.add_color_stop_rgba(0, 0.16, 0.17, 0.18, 0.55)
    r.add_color_stop_rgba(1, 0.0, 0.0, 0.0, 0.0)
    c.set_source(r); c.paint()
    return s


def hexagon(c, cx, cy, R):
    c.new_path()
    for k in range(6):
        a = math.radians(-90 + 60 * k)
        x, y = cx + math.cos(a) * R, cy + math.sin(a) * R
        (c.move_to if k == 0 else c.line_to)(x, y)
    c.close_path()


def mark(c, mono=False):
    """Altıgen kasa + içinde yatay yarık: 'kara üs' işareti."""
    cx = cy = S / 2
    R = S * 0.265
    bone = (1, 1, 1) if mono else (0.93, 0.92, 0.88)
    c.set_line_join(cairo.LINE_JOIN_MITER)
    c.set_source_rgb(*bone)
    c.set_line_width(S * 0.045)
    hexagon(c, cx, cy, R); c.stroke()
    # iç koyu dolgu (mono değilse)
    if not mono:
        c.set_source_rgb(0.02, 0.022, 0.025)
        hexagon(c, cx, cy, R - S * 0.04); c.fill()
    # yarık
    w, h = S * 0.32, S * 0.06
    c.set_source_rgb(*((1, 1, 1) if mono else ORANGE))
    c.rectangle(cx - w / 2, cy - h / 2, w, h); c.fill()


def foreground(mono=False):
    s, c = surf()
    mark(c, mono)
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
fg.crop((int(S*0.2),int(S*0.2),int(S*0.8),int(S*0.8))).resize((512,512), Image.LANCZOS).save('assets/images/logo.png')
full.convert('RGB').save('/tmp/icon_preview.png')
print('ok')

"""Opciones de icono para Lets Go MyCar: un auto sobre la carretera y la palabra MyCar."""
import math, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

S = 1024
OUT = r'C:\Projects\CarplayYoutube\branding\icon-options'
os.makedirs(OUT, exist_ok=True)
FONT_PATH = next(p for p in [r'C:\Windows\Fonts\seguibl.ttf', r'C:\Windows\Fonts\ariblk.ttf', r'C:\Windows\Fonts\segoeuib.ttf'] if os.path.exists(p))


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * max(0, min(1, t))) for i in range(len(a)))


def gradient(stops, vertical=True, diagonal=False):
    img = Image.new('RGB', (S, S))
    px = img.load()
    for y in range(S):
        for x in range(S):
            t = (x + y) / (2 * S) if diagonal else (y / S if vertical else x / S)
            for i in range(len(stops) - 1):
                p0, c0 = stops[i]
                p1, c1 = stops[i + 1]
                if p0 <= t <= p1:
                    px[x, y] = lerp(c0, c1, (t - p0) / (p1 - p0))
                    break
    return img.convert('RGBA')


def text(img, word, y, size=230, fill=(255, 255, 255), shadow=(30, 0, 50, 150), glow=None):
    font = ImageFont.truetype(FONT_PATH, size)
    d = ImageDraw.Draw(img)
    box = d.textbbox((0, 0), word, font=font)
    w, h = box[2] - box[0], box[3] - box[1]
    x, yy = (S - w) / 2 - box[0], y - h / 2 - box[1]
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(layer).text((x, yy + 12), word, font=font, fill=shadow)
    img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(14)))
    if glow:
        g = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        ImageDraw.Draw(g).text((x, yy), word, font=font, fill=glow)
        img.alpha_composite(g.filter(ImageFilter.GaussianBlur(18)))
    ImageDraw.Draw(img).text((x, yy), word, font=font, fill=fill)


def road(img, top_y, top_w, bottom_w, color=(25, 15, 45, 235), dash=(255, 255, 255, 235), edge=None):
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = S / 2
    d.polygon([(cx - top_w / 2, top_y), (cx + top_w / 2, top_y), (cx + bottom_w / 2, S), (cx - bottom_w / 2, S)], fill=color)
    if edge:
        for side in (-1, 1):
            d.line([(cx + side * top_w / 2, top_y), (cx + side * bottom_w / 2, S)], fill=edge, width=10)
    for k in range(6):
        t0, t1 = k / 6, k / 6 + 0.08
        y0 = top_y + (S - top_y) * (t0 ** 1.5)
        y1 = top_y + (S - top_y) * (t1 ** 1.5)
        w0, w1 = 3 + 14 * t0, 3 + 14 * t1
        d.polygon([(cx - w0, y0), (cx + w0, y0), (cx + w1, y1), (cx - w1, y1)], fill=dash)
    img.alpha_composite(layer)


def car_rear(img, cx, base_y, width, body=(242, 61, 92), roof=None, glow_lights=True):
    """Auto visto desde atrás, sobre la carretera."""
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    w = width
    h = w * 0.55
    roof = roof or tuple(max(0, c - 40) for c in body)
    # sombra
    d.ellipse((cx - w * 0.6, base_y - w * 0.05, cx + w * 0.6, base_y + w * 0.09), fill=(0, 0, 0, 110))
    # ruedas
    for side in (-1, 1):
        d.rounded_rectangle((cx + side * w * 0.36 - w * 0.09, base_y - h * 0.22, cx + side * w * 0.36 + w * 0.09, base_y + w * 0.02), radius=w * 0.03, fill=(20, 20, 26, 255))
    # carrocería
    d.rounded_rectangle((cx - w / 2, base_y - h * 0.62, cx + w / 2, base_y - h * 0.08), radius=w * 0.12, fill=body + (255,))
    # techo y vidrio trasero
    d.polygon([(cx - w * 0.36, base_y - h * 0.6), (cx + w * 0.36, base_y - h * 0.6), (cx + w * 0.27, base_y - h * 1.02), (cx - w * 0.27, base_y - h * 1.02)], fill=roof + (255,))
    d.polygon([(cx - w * 0.30, base_y - h * 0.64), (cx + w * 0.30, base_y - h * 0.64), (cx + w * 0.23, base_y - h * 0.96), (cx - w * 0.23, base_y - h * 0.96)], fill=(120, 190, 240, 255))
    # brillo del vidrio
    d.polygon([(cx - w * 0.2, base_y - h * 0.66), (cx - w * 0.1, base_y - h * 0.66), (cx - w * 0.02, base_y - h * 0.94), (cx - w * 0.12, base_y - h * 0.94)], fill=(210, 240, 255, 200))
    # placa
    d.rounded_rectangle((cx - w * 0.13, base_y - h * 0.34, cx + w * 0.13, base_y - h * 0.18), radius=w * 0.02, fill=(255, 214, 10, 255))
    # luces traseras
    lights = []
    for side in (-1, 1):
        box = (cx + side * w * 0.38 - w * 0.09, base_y - h * 0.52, cx + side * w * 0.38 + w * 0.09, base_y - h * 0.4)
        d.rounded_rectangle(box, radius=w * 0.03, fill=(255, 59, 48, 255))
        lights.append(box)
    img.alpha_composite(layer)
    if glow_lights:
        g = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        gd = ImageDraw.Draw(g)
        for box in lights:
            gd.ellipse((box[0] - 30, box[1] - 30, box[2] + 30, box[3] + 30), fill=(255, 70, 60, 150))
        img.alpha_composite(g.filter(ImageFilter.GaussianBlur(22)))


def halo(img, cx, cy, r, width=34, blur=26):
    palette = [(63, 208, 255), (91, 108, 255), (176, 92, 255), (255, 79, 163), (255, 138, 61), (255, 211, 107)]
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i in range(360):
        c = lerp(palette[(i // 60) % 6], palette[(i // 60 + 1) % 6], (i % 60) / 60)
        a0, a1 = math.radians(i), math.radians(i + 1.5)
        d.polygon([(cx, cy), (cx + r * math.cos(a0), cy + r * math.sin(a0)), (cx + r * math.cos(a1), cy + r * math.sin(a1))], fill=c + (255,))
    mask = Image.new('L', (S, S), 0)
    md = ImageDraw.Draw(mask)
    md.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    md.ellipse((cx - r + width, cy - r + width, cx + r - width, cy + r - width), fill=0)
    layer.putalpha(mask)
    img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(blur)))


def save(img, name):
    img.convert('RGB').save(os.path.join(OUT, f'{name}.png'))
    return img


options = []

# A · Atardecer: carretera hacia el horizonte, auto rojo de espaldas, MyCar arriba.
a = gradient([(0, (255, 140, 90)), (0.42, (242, 61, 92)), (1, (88, 36, 200))])
sun = Image.new('RGBA', (S, S), (0, 0, 0, 0))
ImageDraw.Draw(sun).ellipse((S / 2 - 170, 300, S / 2 + 170, 640), fill=(255, 214, 120, 200))
a.alpha_composite(sun.filter(ImageFilter.GaussianBlur(30)))
road(a, 520, 70, 900)
car_rear(a, S / 2, 900, 380, body=(255, 255, 255), roof=(225, 225, 235))
text(a, 'MyCar', 250)
options.append(('A-atardecer', save(a, 'A-atardecer')))

# B · Halo Siri (evolución del icono actual) con el auto sobre la carretera.
b = gradient([(0, (255, 94, 98)), (0.45, (242, 61, 92)), (1, (106, 44, 240))], diagonal=True)
halo(b, S / 2, 330, 260)
road(b, 560, 90, 980)
car_rear(b, S / 2, 930, 360, body=(255, 214, 10), roof=(230, 180, 0))
text(b, 'MyCar', 330)
options.append(('B-halo-siri', save(b, 'B-halo-siri')))

# C · Noche neón: fondo oscuro, carretera con bordes de neón y auto con luces encendidas.
c = gradient([(0, (12, 10, 40)), (1, (40, 12, 70))])
road(c, 500, 60, 960, color=(18, 14, 40, 255), dash=(63, 208, 255, 255), edge=(255, 79, 163, 255))
glowline = Image.new('RGBA', (S, S), (0, 0, 0, 0))
road(glowline, 500, 60, 960, color=(0, 0, 0, 0), dash=(63, 208, 255, 255), edge=(255, 79, 163, 255))
c.alpha_composite(glowline.filter(ImageFilter.GaussianBlur(10)))
car_rear(c, S / 2, 920, 380, body=(242, 61, 92))
text(c, 'MyCar', 260, fill=(255, 255, 255), glow=(63, 208, 255, 255))
options.append(('C-noche-neon', save(c, 'C-noche-neon')))

# D · Vista desde arriba: carretera curva y auto visto desde el aire (estilo mapa).
d_img = gradient([(0, (52, 199, 89)), (1, (10, 125, 78))])
dl = Image.new('RGBA', (S, S), (0, 0, 0, 0))
dd = ImageDraw.Draw(dl)
points = [(S * 0.5 + math.sin(t / 40 * math.pi) * 180, S * 1.05 - t * 30) for t in range(0, 40)]
dd.line(points, fill=(40, 40, 52, 255), width=230, joint='curve')
dd.line(points, fill=(255, 255, 255, 230), width=10, joint='curve')
d_img.alpha_composite(dl)
car = Image.new('RGBA', (S, S), (0, 0, 0, 0))
cd = ImageDraw.Draw(car)
cx, cy = S * 0.5 + math.sin(20 / 40 * math.pi) * 180, S * 1.05 - 20 * 30
cd.rounded_rectangle((cx - 70, cy - 130, cx + 70, cy + 130), radius=55, fill=(242, 61, 92, 255))
cd.rounded_rectangle((cx - 52, cy - 70, cx + 52, cy + 40), radius=30, fill=(120, 190, 240, 255))
cd.rounded_rectangle((cx - 46, cy - 40, cx + 46, cy + 20), radius=18, fill=(242, 61, 92, 255))
for sx in (-1, 1):
    cd.ellipse((cx + sx * 45 - 14, cy - 135, cx + sx * 45 + 14, cy - 110), fill=(255, 255, 200, 255))
shadow = car.filter(ImageFilter.GaussianBlur(14))
d_img.alpha_composite(shadow)
d_img.alpha_composite(car)
text(d_img, 'MyCar', 210, size=210)
options.append(('D-vista-mapa', save(d_img, 'D-vista-mapa')))

# E · Minimal Apple: fondo blanco, carretera degradada y auto rojo; MyCar en color.
e = Image.new('RGBA', (S, S), (250, 250, 252, 255))
road(e, 470, 80, 940, color=(40, 40, 60, 255))
car_rear(e, S / 2, 920, 390, body=(242, 61, 92))
font = ImageFont.truetype(FONT_PATH, 230)
grad_text = gradient([(0, (255, 94, 98)), (1, (106, 44, 240))], vertical=False)
mask = Image.new('L', (S, S), 0)
mdraw = ImageDraw.Draw(mask)
box = mdraw.textbbox((0, 0), 'MyCar', font=font)
mdraw.text(((S - (box[2] - box[0])) / 2 - box[0], 250 - (box[3] - box[1]) / 2 - box[1]), 'MyCar', font=font, fill=255)
e.paste(grad_text, (0, 0), mask)
options.append(('E-minimal-claro', save(e, 'E-minimal-claro')))

# Hoja de comparación con esquinas de iOS
thumb = 300
sheet = Image.new('RGB', (thumb * len(options) + 40 * (len(options) + 1), thumb + 110), (245, 245, 247))
sd = ImageDraw.Draw(sheet)
label_font = ImageFont.truetype(FONT_PATH, 26)
for i, (name, img) in enumerate(options):
    small = img.convert('RGB').resize((thumb, thumb), Image.LANCZOS)
    rmask = Image.new('L', (thumb, thumb), 0)
    ImageDraw.Draw(rmask).rounded_rectangle((0, 0, thumb, thumb), radius=int(thumb * 0.225), fill=255)
    x = 40 + i * (thumb + 40)
    sheet.paste(small, (x, 30), rmask)
    sd.text((x + 8, thumb + 50), name, font=label_font, fill=(40, 40, 50))
sheet.save(os.path.join(OUT, '00-comparacion.png'))
print('ok', [n for n, _ in options])

"""Iconos compuestos a partir de Fluent Emoji 3D (MIT), para opciones sin un emoji exacto:
policía escondida y retén, niveles de tráfico, choque entre dos carros y semáforo dañado/intermitente.
Uso: python compose.py (después de build.py)."""
from PIL import Image, ImageDraw, ImageFilter
from build import fluent, save, gray

S = 512
OFFICER = "Police officer/Default/3D/police_officer_3d_default.png"
CAR = "Automobile/3D/automobile_3d.png"
LIGHT = "Vertical traffic light/3D/vertical_traffic_light_3d.png"
_cache = {}


def get(path):
    if path not in _cache:
        _cache[path] = fluent(path).convert("RGBA")
    return _cache[path].copy()


def fit(img, size):
    img = img.copy()
    box = img.getchannel("A").getbbox()
    if box: img = img.crop(box)  # sin el margen transparente de Fluent
    # Fluent trae 256 px: se escala (también hacia arriba) para que quepa en size x size.
    k = size / max(img.width, img.height)
    return img.resize((max(1, round(img.width * k)), max(1, round(img.height * k))), Image.LANCZOS)


def canvas():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def paste(base, img, x, y):
    base.alpha_composite(img, (int(x), int(y)))


def shadow(img, blur=10, opacity=90):
    a = img.getchannel("A").point(lambda v: v * opacity // 255)
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    sh.putalpha(a)
    return sh.filter(ImageFilter.GaussianBlur(blur))


def badge(base, color, x, y, r=62, inner=None):
    """Círculo con borde blanco (dibujado grande y reducido para bordes suaves)."""
    k = 4
    big = Image.new("RGBA", (r * 2 * k + 40, r * 2 * k + 40), (0, 0, 0, 0))
    d = ImageDraw.Draw(big)
    c = r * k + 20
    d.ellipse((c - r * k, c - r * k + 10, c + r * k, c + r * k + 10), fill=(0, 0, 0, 70))
    d.ellipse((c - r * k, c - r * k, c + r * k, c + r * k), fill="white")
    rr = int(r * k * 0.8)
    d.ellipse((c - rr, c - rr, c + rr, c + rr), fill=color)
    hl = int(rr * 0.55)
    d.ellipse((c - hl, c - rr + 14, c + hl, c - rr + 14 + hl), fill=(255, 255, 255, 70))
    small = big.resize((big.width // k, big.height // k), Image.LANCZOS)
    paste(base, small, x - small.width / 2, y - small.height / 2)
    if inner is not None:
        inner = fit(inner, int(r * 1.15))
        paste(base, inner, x - inner.width / 2, y - inner.height / 2)


def police_hidden():
    b = canvas()
    officer = fit(get(OFFICER), 360)
    paste(b, officer, S - officer.width - 6, 20)
    bush = fit(get("Deciduous tree/3D/deciduous_tree_3d.png"), 420)
    bush = bush.resize((400, 300), Image.LANCZOS)
    paste(b, shadow(bush), 6, 222)
    paste(b, bush, 0, 210)
    return b


def police_checkpoint():
    b = canvas()
    officer = fit(get(OFFICER), 420)
    paste(b, officer, (S - officer.width) / 2, 0)
    barrier = fit(get("Construction/3D/construction_3d.png"), 460)
    barrier = barrier.resize((490, 250), Image.LANCZOS)
    paste(b, shadow(barrier), 15, 268)
    paste(b, barrier, 11, 256)
    return b


def cars(n):
    b = canvas()
    car = get(CAR)
    size = {1: 430, 2: 320, 3: 280}[n]
    positions = {1: [(20, 130)], 2: [(10, 90), (180, 230)], 3: [(0, 60), (110, 160), (220, 260)]}[n]
    for x, y in positions:
        c = fit(car, size)
        paste(b, shadow(c, 8, 80), x + 6, y + 14)
        paste(b, c, x, y)
    return b


def traffic(n, color, stop=False):
    b = cars(n)
    sign = get("Stop sign/3D/stop_sign_3d.png") if stop else None
    if stop:
        s = fit(sign, 190)
        paste(b, shadow(s), 318, 8)
        paste(b, s, 312, 0)
    else:
        badge(b, color, 430, 80)
    return b


def crash():
    b = canvas()
    car = fit(get(CAR), 250)
    # El emoji mira a la izquierda: el de la izquierda se voltea para que choquen de frente.
    left = car.transpose(Image.FLIP_LEFT_RIGHT).rotate(10, resample=Image.BICUBIC, expand=True)
    right = car.rotate(-10, resample=Image.BICUBIC, expand=True)
    paste(b, shadow(left), 6, 250)
    paste(b, left, -4, 236)
    paste(b, shadow(right), 250, 250)
    paste(b, right, 240, 236)
    boom = fit(get("Collision/3D/collision_3d.png"), 300)
    paste(b, boom, (S - boom.width) / 2, 40)
    return b


def light_center(img, rgb):
    """Centro del bombillo de un color (amarillo) en el semáforo original."""
    px = img.load()
    xs = ys = n = 0
    for y in range(img.height):
        for x in range(img.width):
            r, g, bb, a = px[x, y]
            if a > 200 and rgb(r, g, bb):
                xs += x; ys += y; n += 1
    return (xs / n, ys / n) if n else (img.width / 2, img.height / 2)


def light_base():
    img = fit(get(LIGHT), 470)
    b = canvas()
    off = (S - img.width) / 2, (S - img.height) / 2
    return img, off


def light_off():
    img, (x, y) = light_base()
    b = canvas()
    paste(b, gray(img), x, y)
    return b


def light_blinking():
    img, (x, y) = light_base()
    cx, cy = light_center(img, lambda r, g, b: r > 200 and g > 150 and b < 90)
    b = canvas()
    g = gray(img)
    paste(b, g, x, y)
    # Brillo ámbar en el bombillo del medio, con halo.
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(glow)
    gx, gy = x + cx, y + cy
    d.ellipse((gx - 90, gy - 90, gx + 90, gy + 90), fill=(255, 196, 0, 120))
    glow = glow.filter(ImageFilter.GaussianBlur(28))
    b.alpha_composite(glow)
    bulb = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(bulb)
    d.ellipse((gx - 40, gy - 40, gx + 40, gy + 40), fill=(255, 190, 20, 255))
    d.ellipse((gx - 22, gy - 30, gx + 8, gy - 6), fill=(255, 240, 180, 200))
    b.alpha_composite(bulb)
    return b


def light_broken():
    b = light_off()
    warn = fit(get("Warning/3D/warning_3d.png"), 220)
    paste(b, shadow(warn), 290, 300)
    paste(b, warn, 284, 286)
    return b


if __name__ == "__main__":
    out = {
        "sub-police-visible": fit(get(OFFICER), 480),
        "sub-police-hidden": police_hidden(),
        "sub-police-checkpoint": police_checkpoint(),
        "sub-traffic-normal": traffic(1, "#20B879"),
        "sub-traffic-moderate": traffic(2, "#F5B400"),
        "sub-traffic-heavy": traffic(3, "#E8590C"),
        "sub-traffic-standstill": traffic(3, None, stop=True),
        "report-traffic": cars(3),
        "report-accident": crash(),
        "sub-accident-minor": crash(),
        "sub-closure-accident": crash(),
        "sub-hazard-brokenLight": light_broken(),
        "sub-trafficLight-broken": light_broken(),
        "sub-trafficLight-off": light_off(),
        "sub-trafficLight-blinking": light_blinking(),
    }
    for name, image in out.items():
        save(name, image, "ReportIcons")
    print("ok", len(out))

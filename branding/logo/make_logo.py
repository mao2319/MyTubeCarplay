"""Genera el logo de Lets Go MyCar (cuadrícula 2×2 con los íconos de la app) para iOS y Android.

Uso:  python branding/logo/make_logo.py
Salida: branding/logo/ (maestro, iOS, Android Play Store, adaptativo y mipmaps).
"""
import os
from PIL import Image, ImageDraw, ImageChops, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
WALKIE = os.path.join(ROOT, "MyTube", "Resources", "Assets.xcassets", "RadioIcons",
                      "radio-walkie.imageset", "radio-walkie.png")

SS = 2048            # lienzo de trabajo (supersampling 2× sobre 1024)
Q = SS // 2          # tamaño de un cuadrante


def hexrgb(h): h = h.lstrip("#"); return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def diag(size):
    """Máscara L con gradiente diagonal (arriba-izq 0 → abajo-der 255)."""
    v = Image.linear_gradient("L").resize((size, size))
    h = v.transpose(Image.Transpose.TRANSPOSE)
    return ImageChops.add(h, v, scale=2.0)


def gradient(size, stops):
    t = diag(size)
    if len(stops) == 2:
        return Image.composite(Image.new("RGB", (size, size), hexrgb(stops[1])),
                               Image.new("RGB", (size, size), hexrgb(stops[0])), t)
    a, b, c = (Image.new("RGB", (size, size), hexrgb(s)) for s in stops)
    first = Image.composite(b, a, t.point(lambda x: min(255, x * 2)))
    return Image.composite(c, first, t.point(lambda x: max(0, (x - 128) * 2)))


def shadow_paste(base, layer, pos, blur, offset, opacity):
    """Pega una capa RGBA con su sombra suave."""
    alpha = layer.split()[3]
    sh = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    sh.putalpha(alpha.point(lambda a: int(a * opacity)))
    sh = sh.filter(ImageFilter.GaussianBlur(blur))
    base.alpha_composite(sh, (pos[0], pos[1] + offset))
    base.alpha_composite(layer, pos)


# ---------- Cuadrante 1: ícono real del Mapa (port de MapIconContent) ----------
def map_quadrant(s):
    img = gradient(s, ["#3FD0FF", "#1E6FD9"]).convert("RGBA")
    p = int(s * 0.13); w = s - 2 * p; h = w

    # Mapa plegado de tres paneles con calles y parque.
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(layer)
    mask = Image.new("L", (w, h), 0); dm = ImageDraw.Draw(mask)
    pw = w / 3
    for i in range(3):
        x0 = i * pw
        if i % 2 == 0:
            pts = [(x0, 0), (x0 + pw, h * 0.06), (x0 + pw, h), (x0, h - h * 0.06)]
        else:
            pts = [(x0, h * 0.06), (x0 + pw, 0), (x0 + pw, h - h * 0.06), (x0, h)]
        d.polygon(pts, fill=hexrgb("#E3F4E8" if i == 1 else "#F5FBF7") + (255,))
        dm.polygon(pts, fill=255)
    streets = Image.new("RGBA", (w, h), (0, 0, 0, 0)); ds = ImageDraw.Draw(streets)
    sw = max(1, int(w * 0.035))
    ds.line([(0, h * 0.42), (w, h * 0.32)], fill=(255, 255, 255, 255), width=sw)
    ds.line([(w * 0.55, 0), (w * 0.62, h)], fill=(255, 255, 255, 255), width=sw)
    r = w * 0.11
    ds.ellipse([w * 0.2 - r, h * 0.22 - r, w * 0.2 + r, h * 0.22 + r], fill=hexrgb("#9EDCAE") + (255,))
    streets.putalpha(ImageChops.multiply(streets.split()[3], mask))
    layer.alpha_composite(streets)
    shadow_paste(img, layer, (p, p), blur=w * 0.03, offset=int(w * 0.02), opacity=0.2)

    # Ruta (curva cúbica, roja, extremos redondos).
    d = ImageDraw.Draw(img)
    P0 = (p + w * 0.08, p + h - h * 0.1); P3 = (p + w * 0.82, p + h * 0.28)
    C1 = (p + w * 0.55, p + h - h * 0.05); C2 = (p + w * 0.2, p + h * 0.3)
    rw = s * 0.06 / 2
    for k in range(401):
        t = k / 400; u = 1 - t
        x = u**3 * P0[0] + 3 * u * u * t * C1[0] + 3 * u * t * t * C2[0] + t**3 * P3[0]
        y = u**3 * P0[1] + 3 * u * u * t * C1[1] + 3 * u * t * t * C2[1] + t**3 * P3[1]
        d.ellipse([x - rw, y - rw, x + rw, y + rw], fill=hexrgb("#F23D5C"))

    # Pin de destino (círculo rojo con pin blanco).
    pin = Image.new("RGBA", (s, s), (0, 0, 0, 0)); dp = ImageDraw.Draw(pin)
    cx, cy, R = s * 0.74, s * 0.27, s * 0.105
    dp.ellipse([cx - R, cy - R, cx + R, cy + R], fill=hexrgb("#F23D5C") + (255,))
    hr = s * 0.042; hy = cy - s * 0.022
    dp.polygon([(cx - hr * 0.85, hy + hr * 0.5), (cx + hr * 0.85, hy + hr * 0.5), (cx, cy + s * 0.06)], fill=(255, 255, 255, 255))
    dp.ellipse([cx - hr, hy - hr, cx + hr, hy + hr], fill=(255, 255, 255, 255))
    dr = s * 0.016
    dp.ellipse([cx - dr, hy - dr, cx + dr, hy + dr], fill=hexrgb("#F23D5C") + (255,))
    shadow_paste(img, pin, (0, 0), blur=s * 0.02, offset=0, opacity=0.25)

    # Carro sobre la ruta (círculo blanco con carro oscuro).
    car = Image.new("RGBA", (s, s), (0, 0, 0, 0)); dc = ImageDraw.Draw(car)
    cx, cy, R = s * 0.33, s * 0.67, s * 0.125
    dc.ellipse([cx - R, cy - R, cx + R, cy + R], fill=(255, 255, 255, 255))
    ink = hexrgb("#1C1C1E") + (255,)
    bw, bh = s * 0.17, s * 0.05
    dc.rounded_rectangle([cx - bw / 2, cy - bh * 0.2, cx + bw / 2, cy + bh * 0.8], radius=bh * 0.45, fill=ink)
    cw, ch = s * 0.1, s * 0.05
    dc.rounded_rectangle([cx - cw / 2, cy - bh * 0.2 - ch * 0.9, cx + cw / 2, cy], radius=ch * 0.4, fill=ink)
    ww = s * 0.03
    dc.rounded_rectangle([cx - cw / 2 + s * 0.012, cy - bh * 0.2 - ch * 0.7, cx - s * 0.004, cy - bh * 0.25], radius=s * 0.006, fill=(255, 255, 255, 255))
    dc.rounded_rectangle([cx + s * 0.004, cy - bh * 0.2 - ch * 0.7, cx + cw / 2 - s * 0.012, cy - bh * 0.25], radius=s * 0.006, fill=(255, 255, 255, 255))
    wr = s * 0.022
    for wx in (cx - bw * 0.3, cx + bw * 0.3):
        dc.ellipse([wx - wr, cy + bh * 0.8 - wr, wx + wr, cy + bh * 0.8 + wr], fill=ink)
        dc.ellipse([wx - wr * 0.4, cy + bh * 0.8 - wr * 0.4, wx + wr * 0.4, cy + bh * 0.8 + wr * 0.4], fill=(255, 255, 255, 255))
    _ = ww
    shadow_paste(img, car, (0, 0), blur=s * 0.025, offset=int(s * 0.01), opacity=0.3)
    return img


# ---------- Cuadrante 2: walkie real sobre el verde de su tarjeta ----------
def radio_quadrant(s):
    img = gradient(s, ["#3FE0A0", "#17A866", "#0F7A4F"]).convert("RGBA")
    walkie = Image.open(WALKIE).convert("RGBA")
    walkie = walkie.crop(walkie.split()[3].getbbox())   # el PNG trae mucho margen transparente
    box = int(s * 0.62)
    scale = box / max(walkie.size)
    walkie = walkie.resize((round(walkie.width * scale), round(walkie.height * scale)), Image.LANCZOS)
    img.alpha_composite(walkie, ((s - walkie.width) // 2, (s - walkie.height) // 2))
    return img


# ---------- Cuadrantes 3 y 4: símbolos de Juegos y Utilidades ----------
def glyph(kind, s):
    G = int(s * 0.7); f = G / 48.0
    m = Image.new("L", (G, G), 0)

    def rr(dr, x, y, w, h, r, v): dr.rounded_rectangle([x * f, y * f, (x + w) * f, (y + h) * f], radius=r * f, fill=v)
    def rc(dr, x, y, w, h, v): dr.rectangle([x * f, y * f, (x + w) * f, (y + h) * f], fill=v)
    def ci(dr, x, y, r, v): dr.ellipse([(x - r) * f, (y - r) * f, (x + r) * f, (y + r) * f], fill=v)

    if kind == "game":
        d = ImageDraw.Draw(m)
        rr(d, 8, 17, 32, 15, 7.5, 255)
        ci(d, 13.5, 30.5, 7, 255); ci(d, 34.5, 30.5, 7, 255)
        rr(d, 14.6, 21.5, 3.4, 9, 1.2, 0); rr(d, 11.8, 24.3, 9, 3.4, 1.2, 0)
        ci(d, 31, 23.8, 2.3, 0); ci(d, 35.2, 27.6, 2.3, 0)
    else:
        sd = Image.new("L", (G, G), 0); d = ImageDraw.Draw(sd)
        rr(d, 21, 27, 6, 11, 2, 255); rc(d, 22, 24.3, 4, 3, 255)
        rc(d, 22.4, 11, 3.2, 13.6, 255)
        d.polygon([(22.4 * f, 11 * f), (25.6 * f, 11 * f), (24 * f, 6.8 * f)], fill=255)
        sd = sd.rotate(45, resample=Image.BICUBIC, center=(24 * f, 24 * f))
        wr = Image.new("L", (G, G), 0); d2 = ImageDraw.Draw(wr)
        rr(d2, 22, 17, 4, 23, 2, 255); ci(d2, 24, 13.5, 6.6, 255); ci(d2, 24, 9.9, 3.9, 0)
        wr = wr.rotate(-45, resample=Image.BICUBIC, center=(24 * f, 24 * f))
        m = ImageChops.lighter(sd, wr)
    white = Image.new("RGBA", (G, G), (255, 255, 255, 255)); white.putalpha(m)
    return white


def symbol_quadrant(kind, color, s):
    img = Image.new("RGBA", (s, s), hexrgb(color) + (255,))
    g = glyph(kind, s)
    shadow_paste(img, g, ((s - g.width) // 2, (s - g.height) // 2), blur=s * 0.012, offset=int(s * 0.006), opacity=0.18)
    return img


def master(size=1024):
    """Cuadrícula 2×2 a sangre: mapa | radio / juegos | utilidades."""
    canvas = Image.new("RGBA", (SS, SS))
    canvas.paste(map_quadrant(Q), (0, 0))
    canvas.paste(radio_quadrant(Q), (Q, 0))
    canvas.paste(symbol_quadrant("game", "#FF3B30", Q), (0, Q))
    canvas.paste(symbol_quadrant("tools", "#FFB300", Q), (Q, Q))
    return canvas.convert("RGB").resize((size, size), Image.LANCZOS)


def rounded(img, radius_frac=0.225):
    out = img.convert("RGBA")
    m = Image.new("L", out.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, out.width - 1, out.height - 1], radius=int(out.width * radius_frac), fill=255)
    out.putalpha(m)
    return out


def circle(img):
    out = img.convert("RGBA")
    m = Image.new("L", out.size, 0)
    ImageDraw.Draw(m).ellipse([0, 0, out.width - 1, out.height - 1], fill=255)
    out.putalpha(m)
    return out


def save(img, *parts):
    path = os.path.join(HERE, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)
    print(os.path.relpath(path, ROOT))


if __name__ == "__main__":
    base = master(1024)
    # Maestro e iOS (cuadrado, opaco: iOS aplica la máscara).
    save(base, "LetsGoMyCar-logo-1024.png")
    save(rounded(base), "LetsGoMyCar-logo-redondeado-1024.png")
    save(base, "ios", "AppIcon-1024.png")
    # Android: Play Store 512 (cuadrado, Google aplica el redondeo).
    save(base.resize((512, 512), Image.LANCZOS), "android", "playstore-512.png")
    # Android adaptativo (108 dp = 432 px): fondo blanco + logo dentro de la zona segura.
    fg = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    inner = rounded(base.resize((288, 288), Image.LANCZOS), 0.2)
    fg.alpha_composite(inner, (72, 72))
    save(fg, "android", "adaptive", "ic_launcher_foreground.png")
    save(Image.new("RGB", (432, 432), (255, 255, 255)), "android", "adaptive", "ic_launcher_background.png")
    # Android heredado: mipmaps cuadrado redondeado y redondo.
    for folder, px in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)]:
        small = base.resize((px, px), Image.LANCZOS)
        save(rounded(small, 0.2), "android", f"mipmap-{folder}", "ic_launcher.png")
        save(circle(small), "android", f"mipmap-{folder}", "ic_launcher_round.png")

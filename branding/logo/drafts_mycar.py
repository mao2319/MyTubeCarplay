"""Borradores del ícono: control de juegos negro (tipo consola) y «My Car» en el centro.

Uso:  python branding/logo/drafts_mycar.py
Salida: branding/logo/drafts/ (una imagen por variante y una hoja comparativa).
Tipografía: Geist (SIL Open Font License), engrosada con contorno.
"""
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_logo as base  # noqa: E402

HERE = base.HERE
OUT = os.path.join(HERE, "drafts")
FONT = os.path.join(base.ROOT, "..", "CapitalGamesColombia", "node_modules", "next", "dist", "compiled", "@vercel", "og", "Geist-Regular.ttf")
SS, Q = base.SS, base.Q
hexrgb = base.hexrgb


def controller(s):
    """Control negro con cruceta, palancas y botones de colores (sin marcas)."""
    W = int(s * 0.74)
    H = int(W * 0.62)
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    m = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(m)
    # Cuerpo: barra superior y dos empuñaduras redondeadas.
    d.rounded_rectangle([W * 0.08, H * 0.08, W * 0.92, H * 0.62], radius=H * 0.26, fill=255)
    d.ellipse([W * 0.02, H * 0.30, W * 0.40, H * 0.98], fill=255)
    d.ellipse([W * 0.60, H * 0.30, W * 0.98, H * 0.98], fill=255)
    body = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # Negro con un leve brillo arriba.
    grad = Image.linear_gradient("L").resize((W, H)).point(lambda v: 255 - v)
    top = Image.new("RGBA", (W, H), hexrgb("#3A3A3E") + (255,))
    bottom = Image.new("RGBA", (W, H), hexrgb("#0B0B0C") + (255,))
    body = Image.composite(top, bottom, grad)
    body.putalpha(m)
    layer.alpha_composite(body)
    dr = ImageDraw.Draw(layer)
    # Cruceta (izquierda abajo).
    cx, cy, a, t = W * 0.36, H * 0.58, W * 0.075, W * 0.028
    dr.rounded_rectangle([cx - a, cy - t, cx + a, cy + t], radius=t * 0.4, fill=hexrgb("#5A5A60"))
    dr.rounded_rectangle([cx - t, cy - a, cx + t, cy + a], radius=t * 0.4, fill=hexrgb("#5A5A60"))
    # Palancas: izquierda arriba, derecha abajo.
    for (px, py) in [(W * 0.24, H * 0.36), (W * 0.62, H * 0.58)]:
        r = W * 0.075
        dr.ellipse([px - r, py - r, px + r, py + r], fill=hexrgb("#1C1C1F"), outline=hexrgb("#4A4A50"), width=max(2, int(W * 0.008)))
        r2 = r * 0.62
        dr.ellipse([px - r2, py - r2, px + r2, py + r2], fill=hexrgb("#2C2C30"))
    # Botones de colores (derecha arriba), en rombo.
    bx, by, gap, br = W * 0.76, H * 0.36, W * 0.065, W * 0.034
    for (ox, oy, color) in [(0, gap, "#30D158"), (gap, 0, "#FF453A"), (-gap, 0, "#0A84FF"), (0, -gap, "#FFD60A")]:
        dr.ellipse([bx + ox - br, by + oy - br, bx + ox + br, by + oy + br], fill=hexrgb(color))
    # Botón central redondo (genérico).
    gr = W * 0.045
    dr.ellipse([W * 0.5 - gr, H * 0.22 - gr, W * 0.5 + gr, H * 0.22 + gr], fill=hexrgb("#E5E5EA"))
    dr.ellipse([W * 0.5 - gr * 0.55, H * 0.22 - gr * 0.55, W * 0.5 + gr * 0.55, H * 0.22 + gr * 0.55], fill=hexrgb("#1C1C1F"))
    return layer


def game_quadrant(s, background):
    img = Image.new("RGBA", (s, s), hexrgb(background) + (255,))
    c = controller(s)
    base.shadow_paste(img, c, ((s - c.width) // 2, (s - c.height) // 2 + int(s * 0.03)),
                      blur=s * 0.02, offset=int(s * 0.012), opacity=0.35)
    return img


def grid(game_bg="#FF2D55"):
    canvas = Image.new("RGBA", (SS, SS))
    canvas.paste(base.map_quadrant(Q), (0, 0))
    canvas.paste(base.radio_quadrant(Q), (Q, 0))
    canvas.paste(game_quadrant(Q, game_bg), (0, Q))
    canvas.paste(base.symbol_quadrant("wheel", "#AF52DE", Q), (Q, Q))
    return canvas


def text_bold(draw, xy, text, font, fill, stroke):
    draw.text(xy, text, font=font, fill=fill, anchor="mm", stroke_width=stroke, stroke_fill=fill)


def badge(canvas, variant):
    """«My Car» en el centro exacto, donde se juntan los cuatro cuadrantes."""
    c = SS // 2
    layer = Image.new("RGBA", (SS, SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    if variant == "A":   # círculo blanco con «MY CAR» en dos líneas
        r = SS * 0.17
        d.ellipse([c - r, c - r, c + r, c + r], fill=(255, 255, 255, 255))
        f = ImageFont.truetype(FONT, int(SS * 0.075))
        text_bold(d, (c, c - SS * 0.04), "MY", f, hexrgb("#1C1C1E"), int(SS * 0.0035))
        text_bold(d, (c, c + SS * 0.045), "CAR", f, hexrgb("#1C1C1E"), int(SS * 0.0035))
    elif variant == "B":  # cápsula negra «My Car»
        w, h = SS * 0.46, SS * 0.16
        d.rounded_rectangle([c - w / 2, c - h / 2, c + w / 2, c + h / 2], radius=h / 2, fill=hexrgb("#111113") + (255,))
        f = ImageFont.truetype(FONT, int(SS * 0.085))
        text_bold(d, (c, c + SS * 0.002), "My Car", f, (255, 255, 255), int(SS * 0.003))
    elif variant == "C":  # círculo blanco con aro de color y «MyCar» con el «Car» en rojo
        r = SS * 0.175
        d.ellipse([c - r, c - r, c + r, c + r], fill=hexrgb("#FF2D55") + (255,))
        r2 = r * 0.88
        d.ellipse([c - r2, c - r2, c + r2, c + r2], fill=(255, 255, 255, 255))
        f = ImageFont.truetype(FONT, int(SS * 0.07))
        text_bold(d, (c, c - SS * 0.038), "My", f, hexrgb("#1C1C1E"), int(SS * 0.0035))
        text_bold(d, (c, c + SS * 0.045), "Car", f, hexrgb("#FF2D55"), int(SS * 0.0035))
    else:                 # "D": cápsula blanca con un carrito y «My Car»
        w, h = SS * 0.56, SS * 0.17
        d.rounded_rectangle([c - w / 2, c - h / 2, c + w / 2, c + h / 2], radius=h / 2, fill=(255, 255, 255, 255))
        # Carrito simple a la izquierda.
        ix, iy, k = c - w / 2 + h * 0.62, c + SS * 0.004, SS * 0.05
        ink = hexrgb("#1C1C1E")
        d.rounded_rectangle([ix - k, iy - k * 0.2, ix + k, iy + k * 0.45], radius=k * 0.3, fill=ink)
        d.rounded_rectangle([ix - k * 0.6, iy - k * 0.65, ix + k * 0.6, iy], radius=k * 0.3, fill=ink)
        for wx in (ix - k * 0.55, ix + k * 0.55):
            d.ellipse([wx - k * 0.22, iy + k * 0.3, wx + k * 0.22, iy + k * 0.74], fill=ink)
        f = ImageFont.truetype(FONT, int(SS * 0.08))
        text_bold(d, (c + h * 0.32, c), "My Car", f, ink, int(SS * 0.003))
    out = canvas.copy()
    base.shadow_paste(out, layer, (0, 0), blur=SS * 0.012, offset=int(SS * 0.008), opacity=0.35)
    return out


def rounded(img):
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, img.width - 1, img.height - 1], radius=int(img.width * 0.225), fill=255)
    out = img.copy()
    out.putalpha(m)
    return out


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    g = grid()
    sheet = Image.new("RGBA", (2 * 560 + 60, 2 * 600 + 40), (242, 242, 247, 255))
    labels = {"A": "A · Círculo blanco", "B": "B · Cápsula negra", "C": "C · Círculo con aro", "D": "D · Cápsula con carro"}
    font = ImageFont.truetype(FONT, 30)
    for i, v in enumerate("ABCD"):
        icon = badge(g, v).resize((1024, 1024), Image.LANCZOS)
        icon.convert("RGB").save(os.path.join(OUT, f"borrador-{v}.png"))
        small = rounded(icon.resize((520, 520), Image.LANCZOS))
        x, y = 20 + (i % 2) * 580, 20 + (i // 2) * 600
        sheet.alpha_composite(small, (x + 20, y))
        ImageDraw.Draw(sheet).text((x + 280, y + 548), labels[v], font=font, fill=(28, 28, 30), anchor="mm")
    sheet.convert("RGB").save(os.path.join(OUT, "comparar-borradores.png"))
    print(os.path.join(OUT, "comparar-borradores.png"))


# ---------- Ronda 2: borrador B con volante moderno negro ----------

def wheel(s, style):
    """Volante deportivo negro: aro con base plana, tres radios y centro; con brillo de cuero."""
    W = int(s * 0.66)
    k = 4  # supersampling interno para bordes suaves
    S = W * k
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    c, R, ring = S / 2, S * 0.47, S * 0.095
    flat = style in ("sport", "stitch")
    # Aro.
    d.ellipse([c - R, c - R, c + R, c + R], fill=255)
    d.ellipse([c - R + ring, c - R + ring, c + R - ring, c + R - ring], fill=0)
    if flat:  # base plana (D-shape), como los volantes deportivos
        cut = c + R * 0.74
        d.rectangle([0, cut, S, S], fill=0)
        d.rounded_rectangle([c - R * 0.62, cut - ring * 0.98, c + R * 0.62, cut + ring * 0.02], radius=ring * 0.5, fill=255)
    # Radios: dos horizontales y uno inferior, anchos y modernos.
    spoke = S * 0.11
    d.rounded_rectangle([c - R + ring * 0.5, c - spoke * 0.55, c + R - ring * 0.5, c + spoke * 0.55], radius=spoke * 0.5, fill=255)
    d.polygon([(c - spoke * 0.75, c), (c + spoke * 0.75, c), (c + spoke * 0.45, c + R * (0.72 if flat else 0.9)),
               (c - spoke * 0.45, c + R * (0.72 if flat else 0.9))], fill=255)
    # Centro (airbag).
    hub = S * 0.17
    d.rounded_rectangle([c - hub, c - hub * 0.78, c + hub, c + hub * 0.92], radius=hub * 0.55, fill=255)
    m = m.resize((W, W), Image.LANCZOS)

    # Color: negro con degradado (brillo arriba).
    grad = Image.linear_gradient("L").resize((W, W)).point(lambda v: 255 - v)
    top = Image.new("RGBA", (W, W), hexrgb("#4A4A50") + (255,))
    bottom = Image.new("RGBA", (W, W), hexrgb("#08080A") + (255,))
    body = Image.composite(top, bottom, grad)
    body.putalpha(m)
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    layer.alpha_composite(body)
    dr = ImageDraw.Draw(layer)
    cw, rw = W / 2, W * 0.47
    if style == "stitch":  # costura roja en la parte superior del aro
        sr = rw - W * 0.0475
        dr.arc([cw - sr, cw - sr, cw + sr, cw + sr], start=200, end=340, fill=hexrgb("#FF2D55"), width=max(2, int(W * 0.012)))
    if style == "outline":  # contorno blanco fino para que resalte sobre el morado
        edge = m.filter(ImageFilter.MaxFilter(5))
        ring_layer = Image.new("RGBA", (W, W), (255, 255, 255, 0))
        ring_layer.putalpha(ImageChops.subtract(edge, m).point(lambda v: min(255, v * 2)))
        layer = Image.alpha_composite(ring_layer, layer)
        dr = ImageDraw.Draw(layer)
    # Emblema del centro: círculo plateado.
    er = W * 0.045
    dr.ellipse([cw - er, cw - er * 0.4 - er, cw + er, cw - er * 0.4 + er], fill=hexrgb("#C7C7CC"))
    # Brillo suave sobre el aro superior.
    shine = Image.new("L", (W, W), 0)
    ImageDraw.Draw(shine).arc([cw - rw * 0.93, cw - rw * 0.93, cw + rw * 0.93, cw + rw * 0.93], start=215, end=325,
                              fill=70, width=max(2, int(W * 0.02)))
    shine = shine.filter(ImageFilter.GaussianBlur(W * 0.006))
    white = Image.new("RGBA", (W, W), (255, 255, 255, 0))
    white.putalpha(ImageChops.multiply(shine, m))
    layer.alpha_composite(white)
    return layer


def wheel_quadrant(s, style, background="#AF52DE"):
    img = Image.new("RGBA", (s, s), hexrgb(background) + (255,))
    w = wheel(s, style)
    base.shadow_paste(img, w, ((s - w.width) // 2, (s - w.height) // 2), blur=s * 0.02, offset=int(s * 0.012), opacity=0.35)
    return img


def grid_b(style):
    canvas = Image.new("RGBA", (SS, SS))
    canvas.paste(base.map_quadrant(Q), (0, 0))
    canvas.paste(base.radio_quadrant(Q), (Q, 0))
    canvas.paste(game_quadrant(Q, "#FF2D55"), (0, Q))
    canvas.paste(wheel_quadrant(Q, style), (Q, Q))
    return badge(canvas, "B")


def round2():
    from PIL import ImageChops as _  # noqa: F401
    styles = [("sport", "B1 · Deportivo, base plana"), ("classic", "B2 · Clásico redondo"),
              ("stitch", "B3 · Deportivo con costura"), ("outline", "B4 · Redondo con contorno")]
    sheet = Image.new("RGBA", (2 * 560 + 60, 2 * 600 + 40), (242, 242, 247, 255))
    font = ImageFont.truetype(FONT, 30)
    for i, (style, label) in enumerate(styles):
        icon = grid_b(style).resize((1024, 1024), Image.LANCZOS)
        icon.convert("RGB").save(os.path.join(OUT, f"borrador-{label.split(' ')[0]}.png"))
        small = rounded(icon.resize((520, 520), Image.LANCZOS))
        x, y = 20 + (i % 2) * 580, 20 + (i // 2) * 600
        sheet.alpha_composite(small, (x + 20, y))
        ImageDraw.Draw(sheet).text((x + 280, y + 548), label, font=font, fill=(28, 28, 30), anchor="mm")
    path = os.path.join(OUT, "comparar-volantes.png")
    sheet.convert("RGB").save(path)
    print(path)

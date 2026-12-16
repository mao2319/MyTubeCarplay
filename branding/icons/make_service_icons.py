"""Íconos Fluent 3D de los servicios de ayuda (grúa, ambulancia, policía, talleres) y del accidente."""
import os, sys
from PIL import Image, ImageFilter

SRC = sys.argv[1]          # carpeta con las piezas descargadas de Fluent Emoji (MIT)
OUT = sys.argv[2]          # MyTube/Resources/Assets.xcassets/HelpIcons
SIZE = 256


def load(name):
    im = Image.open(os.path.join(SRC, name + ".png"))
    im.load()
    if im.format != "PNG":
        raise SystemExit(f"{name} no es PNG")
    return im.convert("RGBA").resize((SIZE, SIZE), Image.LANCZOS)


def badge(base, piece, size, pos, rotate=0):
    """Pega una pieza pequeña con sombra suave (insignia)."""
    p = piece.resize((size, size), Image.LANCZOS)
    if rotate:
        p = p.rotate(rotate, resample=Image.BICUBIC, expand=False)
    shadow = Image.new("RGBA", p.size, (0, 0, 0, 0))
    shadow.putalpha(p.split()[3].point(lambda a: int(a * 0.35)))
    shadow = shadow.filter(ImageFilter.GaussianBlur(5))
    out = base.copy()
    out.alpha_composite(shadow, (pos[0] + 2, pos[1] + 5))
    out.alpha_composite(p, pos)
    return out


def shrink(im, scale, offset=(0, 0)):
    """La base un poco más pequeña, para dejar espacio a la insignia."""
    s = int(SIZE * scale)
    small = im.resize((s, s), Image.LANCZOS)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.alpha_composite(small, ((SIZE - s) // 2 + offset[0], (SIZE - s) // 2 + offset[1]))
    return canvas


def save(im, name):
    folder = os.path.join(OUT, f"{name}.imageset")
    os.makedirs(folder, exist_ok=True)
    im.save(os.path.join(folder, f"{name}.png"))
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        f.write('{"images": [{"filename": "%s.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}' % name)
    print(name)


truck, hook, car, moto, wrench = (load(n) for n in ["pickup_truck", "hook", "automobile", "motorcycle", "wrench"])

def tow_truck():
    """Grúa: camioneta con un brazo desde el platón y el gancho colgando del cable."""
    base = shrink(truck, 0.86, (-18, 26))
    ss = 4
    layer = Image.new("RGBA", (SIZE * ss, SIZE * ss), (0, 0, 0, 0))
    from PIL import ImageDraw
    d = ImageDraw.Draw(layer)
    start, tip = (176 * ss, 158 * ss), (226 * ss, 52 * ss)
    d.line([start, tip], fill=(74, 82, 98, 255), width=17 * ss)                      # brazo
    d.line([(start[0] - 3 * ss, start[1] - 2 * ss), (tip[0] - 3 * ss, tip[1] - 2 * ss)],
           fill=(122, 132, 150, 255), width=6 * ss)                                    # brillo
    for (x, y), r in [(start, 10), (tip, 9)]:
        d.ellipse([x - r * ss, y - r * ss, x + r * ss, y + r * ss], fill=(58, 64, 78, 255))
    d.line([tip, (tip[0], 96 * ss)], fill=(50, 54, 64, 255), width=4 * ss)           # cable
    layer = layer.resize((SIZE, SIZE), Image.LANCZOS)
    out = base.copy()
    out.alpha_composite(layer)
    return badge(out, hook, 74, (192, 86))


save(tow_truck(), "help-svc-tow")
save(load("ambulance"), "help-svc-ambulance")
save(load("police_car"), "help-svc-police")
# Talleres: el vehículo con una llave inglesa como insignia.
save(badge(shrink(car, 0.88, (-12, -8)), wrench, 120, (128, 128)), "help-svc-mechanicCar")
save(badge(shrink(moto, 0.88, (-12, -8)), wrench, 120, (128, 128)), "help-svc-mechanicMoto")
# Accidente (nuevo tipo de ayuda).
save(load("collision"), "help-accident")

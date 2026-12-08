"""Iconos de reportes y avatares de conductor.
- Microsoft Fluent Emoji 3D (licencia MIT) cuando existe.
- Propios (estilo 3D parecido) cuando no: persona sospechosa con antifaz y cámara de velocidad.
Uso: python build.py  (requiere Edge y Pillow)."""
import io, json, pathlib, subprocess, urllib.parse
from PIL import Image

HERE = pathlib.Path(__file__).parent
ROOT = HERE.parent.parent / "MyTube/Resources/Assets.xcassets"
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
FLUENT = "https://raw.githubusercontent.com/microsoft/fluentui-emoji/main/assets/"

REPORTS = {
    "traffic": "Automobile/3D/automobile_3d.png",
    "police": "Police officer/Default/3D/police_officer_3d_default.png",
    "accident": "Collision/3D/collision_3d.png",
    "hazard": "Warning/3D/warning_3d.png",
    "weather": "Cloud with rain/3D/cloud_with_rain_3d.png",
    "closure": "No entry/3D/no_entry_3d.png",
    "roadside": "Hammer and wrench/3D/hammer_and_wrench_3d.png",
    "trafficLight": "Vertical traffic light/3D/vertical_traffic_light_3d.png",
    "help": "Sos button/3D/sos_button_3d.png",
    "star": "Glowing star/3D/glowing_star_3d.png",
}
# Icono de cada opción de reporte (sub-<tipo>-<opción>). "gray:" = versión apagada; "file:" = icono propio.
# Ayuda en la vía (roadside) y SOS usan los iconos help-* que ya existen.
SUBTYPES = {
    "traffic": {"moderate": "Turtle/3D/turtle_3d.png", "heavy": "Snail/3D/snail_3d.png", "standstill": "Stop sign/3D/stop_sign_3d.png"},
    "police": {"visible": "Police car/3D/police_car_3d.png", "hidden": "Detective/Default/3D/detective_3d_default.png",
               "checkpoint": "Police car light/3D/police_car_light_3d.png"},
    "accident": {"minor": "Collision/3D/collision_3d.png", "major": "Ambulance/3D/ambulance_3d.png",
                 "otherSide": "Oncoming automobile/3D/oncoming_automobile_3d.png"},
    "hazard": {"pothole": "Hole/3D/hole_3d.png", "object": "Rock/3D/rock_3d.png", "construction": "Construction/3D/construction_3d.png",
               "stoppedVehicle": "Pickup truck/3D/pickup_truck_3d.png", "animal": "Cow/3D/cow_3d.png",
               "brokenLight": "gray:Vertical traffic light/3D/vertical_traffic_light_3d.png"},
    "weather": {"flood": "Water wave/3D/water_wave_3d.png", "fog": "Fog/3D/fog_3d.png", "heavyRain": "Cloud with rain/3D/cloud_with_rain_3d.png",
                "hail": "Ice/3D/ice_3d.png", "ice": "Snowflake/3D/snowflake_3d.png"},
    "camera": {"speed": "file:camera.png", "redLight": "Vertical traffic light/3D/vertical_traffic_light_3d.png",
               "fotomulta": "Camera with flash/3D/camera_with_flash_3d.png"},
    "closure": {"works": "Construction/3D/construction_3d.png", "accident": "Collision/3D/collision_3d.png",
                "event": "Party popper/3D/party_popper_3d.png"},
    "suspicious": {"person": "file:suspicious.png", "robbery": "Ninja/Default/3D/ninja_3d_default.png",
                   "motorbike": "Motorcycle/3D/motorcycle_3d.png", "trafficLightRobbery": "Money with wings/3D/money_with_wings_3d.png"},
    "trafficLight": {"off": "gray:Vertical traffic light/3D/vertical_traffic_light_3d.png",
                     "blinking": "Vertical traffic light/3D/vertical_traffic_light_3d.png", "broken": "Wrench/3D/wrench_3d.png"},
}

# Servicios cercanos nuevos (service-<id>), Fluent Emoji 3D.
SERVICES = {
    "fastFood": "Hamburger/3D/hamburger_3d.png", "pizza": "Pizza/3D/pizza_3d.png", "cafe": "Hot beverage/3D/hot_beverage_3d.png",
    "bakery": "Croissant/3D/croissant_3d.png", "bar": "Clinking beer mugs/3D/clinking_beer_mugs_3d.png",
    "supermarket": "Shopping cart/3D/shopping_cart_3d.png", "mall": "Shopping bags/3D/shopping_bags_3d.png",
    "bank": "Bank/3D/bank_3d.png", "airport": "Airplane departure/3D/airplane_departure_3d.png",
    "busStation": "Bus stop/3D/bus_stop_3d.png", "cinema": "Clapper board/3D/clapper_board_3d.png",
}

AVATARS = {
    "man": "Man", "woman": "Woman", "person": "Person", "beard": "Man beard", "curly": "Woman curly hair",
    "red": "Woman red hair", "curlyman": "Man curly hair", "blonde": "Woman blonde hair", "white": "Man white hair",
    "bald": "Man bald", "older": "Older person", "turban": "Woman wearing turban",
}

# Más avatares (Fluent Emoji 3D, MIT): tonos de piel, oficios y divertidos. clave -> ruta.
def _p(name, tone="Default"):
    file = name.lower().replace(" ", "_")
    return f"{name}/{tone}/3D/{file}_3d_{tone.lower()}.png"

AVATARS_PEOPLE = {
    "man-ml": _p("Man", "Medium-Light"), "man-m": _p("Man", "Medium"), "man-md": _p("Man", "Medium-Dark"), "man-d": _p("Man", "Dark"),
    "woman-ml": _p("Woman", "Medium-Light"), "woman-m": _p("Woman", "Medium"), "woman-md": _p("Woman", "Medium-Dark"), "woman-d": _p("Woman", "Dark"),
    "beard-md": _p("Man beard", "Medium-Dark"), "curly-d": _p("Woman curly hair", "Dark"), "curlyman-d": _p("Man curly hair", "Dark"),
    "redman": _p("Man red hair"), "whitewoman": _p("Woman white hair"), "baldwoman": _p("Woman bald"),
    "oldman": _p("Old man"), "oldwoman": _p("Old woman"), "headscarf": _p("Woman with headscarf"), "tuxedo": _p("Man in tuxedo"),
}
AVATARS_JOBS = {
    "mechanic-m": _p("Man mechanic"), "mechanic-w": _p("Woman mechanic"), "pilot-m": _p("Man pilot"), "pilot-w": _p("Woman pilot"),
    "firefighter": _p("Man firefighter"), "health-w": _p("Woman health worker"), "health-m": _p("Man health worker"),
    "builder-m": _p("Man construction worker"), "builder-w": _p("Woman construction worker"), "farmer-m": _p("Man farmer"),
    "farmer-w": _p("Woman farmer"), "cook-m": _p("Man cook"), "cook-w": _p("Woman cook"), "tech-m": _p("Man technologist"),
    "tech-w": _p("Woman technologist"), "office-m": _p("Man office worker"), "office-w": _p("Woman office worker"),
    "teacher-w": _p("Woman teacher"), "student-m": _p("Man student"), "student-w": _p("Woman student"),
    "scientist-m": _p("Man scientist"), "scientist-w": _p("Woman scientist"), "artist-m": _p("Man artist"), "artist-w": _p("Woman artist"),
    "singer-m": _p("Man singer"), "singer-w": _p("Woman singer"), "astronaut-m": _p("Man astronaut"), "astronaut-w": _p("Woman astronaut"),
    "detective-m": _p("Man detective"), "detective-w": _p("Woman detective"),
}
AVATARS_FUN = {
    "hero-m": _p("Man superhero"), "hero-w": _p("Woman superhero"), "mage-m": _p("Man mage"), "mage-w": _p("Woman mage"),
    "ninja": _p("Ninja"), "prince": _p("Prince"), "princess": _p("Princess"), "santa": _p("Santa claus"),
    "cool": "Smiling face with sunglasses/3D/smiling_face_with_sunglasses_3d.png", "cowboy": "Cowboy hat face/3D/cowboy_hat_face_3d.png",
    "starstruck": "Star-struck/3D/star-struck_3d.png", "fox": "Fox/3D/fox_3d.png", "tiger": "Tiger face/3D/tiger_face_3d.png",
    "lion": "Lion/3D/lion_3d.png", "panda": "Panda/3D/panda_3d.png", "dog": "Dog face/3D/dog_face_3d.png", "cat": "Cat face/3D/cat_face_3d.png",
    "monkey": "Monkey face/3D/monkey_face_3d.png", "koala": "Koala/3D/koala_3d.png", "frog": "Frog/3D/frog_3d.png", "owl": "Owl/3D/owl_3d.png",
    "unicorn": "Unicorn/3D/unicorn_3d.png", "robot": "Robot/3D/robot_3d.png", "alien": "Alien/3D/alien_3d.png", "ghost": "Ghost/3D/ghost_3d.png",
}

SVG = {
    # Persona con gorra y antifaz negro.
    "suspicious": """
<defs>
 <radialGradient id="skin" cx=".42" cy=".35" r=".75"><stop offset="0" stop-color="#FFD9B3"/><stop offset=".7" stop-color="#F2B27C"/><stop offset="1" stop-color="#C98352"/></radialGradient>
 <linearGradient id="cap" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5B6170"/><stop offset="1" stop-color="#1F232B"/></linearGradient>
 <linearGradient id="mask" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3B3F4A"/><stop offset="1" stop-color="#0B0C10"/></linearGradient>
 <linearGradient id="hood" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4A5060"/><stop offset="1" stop-color="#14161C"/></linearGradient>
 <filter id="sh"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity=".35"/></filter>
</defs>
<g filter="url(#sh)">
 <path d="M150 960 Q160 700 512 660 Q864 700 874 960Z" fill="url(#hood)"/>
 <circle cx="512" cy="470" r="250" fill="url(#skin)"/>
 <path d="M262 420 Q270 190 512 180 Q754 190 762 420 Q640 360 512 360 Q384 360 262 420Z" fill="url(#cap)"/>
 <path d="M300 440 Q512 400 724 440 L744 470 Q512 440 280 470Z" fill="#2A2E37"/>
 <path d="M272 470 Q512 420 752 470 Q760 560 690 580 Q600 600 560 540 Q512 520 464 540 Q424 600 334 580 Q264 560 272 470Z" fill="url(#mask)"/>
 <ellipse cx="404" cy="510" rx="56" ry="30" fill="#F4F4F6"/><circle cx="414" cy="512" r="20" fill="#20232B"/>
 <ellipse cx="620" cy="510" rx="56" ry="30" fill="#F4F4F6"/><circle cx="630" cy="512" r="20" fill="#20232B"/>
 <path d="M440 640 Q512 610 584 640" fill="none" stroke="#9A5B33" stroke-width="16" stroke-linecap="round"/>
 <path d="M300 300 Q360 240 470 230" fill="none" stroke="#fff" stroke-opacity=".25" stroke-width="18" stroke-linecap="round"/>
</g>""",
    # Cámara de velocidad en poste con flash y velocímetro.
    "camera": """
<defs>
 <linearGradient id="body" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFE27A"/><stop offset=".55" stop-color="#F5B400"/><stop offset="1" stop-color="#B87900"/></linearGradient>
 <linearGradient id="pole" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#6B7180"/><stop offset=".5" stop-color="#C9CED8"/><stop offset="1" stop-color="#5A606D"/></linearGradient>
 <radialGradient id="lens" cx=".4" cy=".35" r=".7"><stop offset="0" stop-color="#7FD3FF"/><stop offset=".45" stop-color="#1D3E6E"/><stop offset="1" stop-color="#05070C"/></radialGradient>
 <linearGradient id="dial" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#DADDE4"/></linearGradient>
 <filter id="sh"><feDropShadow dx="0" dy="16" stdDeviation="18" flood-color="#000" flood-opacity=".35"/></filter>
</defs>
<g filter="url(#sh)">
 <rect x="476" y="560" width="72" height="400" rx="20" fill="url(#pole)"/>
 <rect x="372" y="930" width="280" height="50" rx="25" fill="#4B505C"/>
 <rect x="170" y="250" width="560" height="330" rx="70" fill="url(#body)"/>
 <path d="M730 330 L860 280 L860 530 L730 480Z" fill="#E5A300"/>
 <rect x="170" y="250" width="560" height="80" rx="40" fill="#fff" fill-opacity=".22"/>
 <circle cx="560" cy="415" r="112" fill="#2A2E37"/><circle cx="560" cy="415" r="86" fill="url(#lens)"/>
 <circle cx="530" cy="385" r="22" fill="#fff" fill-opacity=".75"/>
 <circle cx="300" cy="415" r="92" fill="url(#dial)" stroke="#E53935" stroke-width="22"/>
 <path d="M240 445 A70 70 0 0 1 360 445" fill="none" stroke="#9AA1AE" stroke-width="10" stroke-linecap="round"/>
 <path d="M300 430 L345 375" stroke="#E53935" stroke-width="14" stroke-linecap="round"/>
 <circle cx="300" cy="430" r="14" fill="#2A2E37"/>
 <path d="M820 170 L870 110 M870 230 L950 210 M760 150 L760 80" stroke="#FFE27A" stroke-width="26" stroke-linecap="round"/>
</g>""",
}


def save(name, image, folder):
    target = ROOT / folder
    target.mkdir(exist_ok=True)
    (target / "Contents.json").write_text('{"info":{"author":"xcode","version":1}}')
    image = image.convert("RGBA")
    image.thumbnail((256, 256), Image.LANCZOS)
    d = target / f"{name}.imageset"
    d.mkdir(exist_ok=True)
    image.save(d / f"{name}.png", optimize=True)
    (d / "Contents.json").write_text(json.dumps({"images": [{"filename": f"{name}.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}))


def fluent(path):
    data = subprocess.run(["curl", "-sfL", FLUENT + urllib.parse.quote(path)], capture_output=True, check=True).stdout
    return Image.open(io.BytesIO(data))


def gray(image):
    """Semáforo apagado o dañado: sin color y un poco más oscuro, conservando la transparencia."""
    image = image.convert("RGBA")
    alpha = image.getchannel("A")
    g = image.convert("L").point(lambda v: int(v * 0.8)).convert("RGBA")
    g.putalpha(alpha)
    return g


def render(body):
    page = HERE / "_t.html"
    shot = HERE / "_t.png"
    page.write_text(f'<body style="margin:0;background:transparent"><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="512" height="512">{body}</svg>', encoding="utf-8")
    subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--default-background-color=00000000",
                    "--window-size=512,512", f"--screenshot={shot}", page.as_uri()], check=True, capture_output=True, timeout=90)
    image = Image.open(shot).convert("RGBA")
    page.unlink()
    shot.unlink()
    return image


if __name__ == "__main__":
    for key, path in REPORTS.items():
        save(f"report-{key}", fluent(path), "ReportIcons")
    for key, body in SVG.items():
        image = render(body)
        image.save(HERE / f"{key}.png")
        save(f"report-{key}", image, "ReportIcons")
    for kind, options in SUBTYPES.items():
        for option, source in options.items():
            if source.startswith("file:"):
                image = Image.open(HERE / source[5:])
            elif source.startswith("gray:"):
                image = gray(fluent(source[5:]))
            else:
                image = fluent(source)
            save(f"sub-{kind}-{option}", image, "ReportIcons")
    for key, path in SERVICES.items():
        save(f"service-{key}", fluent(path), "ServiceIcons")
    for key, name in AVATARS.items():
        file = name.lower().replace(" ", "_")
        save(f"avatar-{key}", fluent(f"{name}/Default/3D/{file}_3d_default.png"), "DriverAvatars")
    for group in (AVATARS_PEOPLE, AVATARS_JOBS, AVATARS_FUN):
        for key, path in group.items():
            save(f"avatar-{key}", fluent(path), "DriverAvatars")
    print("ok")

"""Pravi katalog slika iz paketa ikonica (folder sa manifest.json i artikli/*.png).

Upotreba:  py tool/ikone_artikala.py "C:\\Users\\...\\korzo_artikli"

Svaka ikonica se izreže na isti kvadrat (bez okvira kartice iz paketa, da crtež
popuni pločicu na telefonu) i snimi kao supabase/slike/<NAZIV>.png, umjesto stare
slike istog naziva. Ikonice koje u paketu ne prikazuju artikal tačno (točeno pivo
kao flaša, kafa i kapućino kao ista šolja, pivo i vino kao flaša žestine, King kao
čokolada) se ovdje crtaju ponovo, u istom stilu. Probne slike sa slovima dijakritike
(ČAJ, ĐUS...) dobijaju ikonicu svog artikla. Na kraju se pravi supabase/slike.sql.

Naziv slike ostaje isti, pa artikli zadržavaju svoju sliku; telefon novu sliku
preuzme pri prijavi ili osvježavanju.

Potrebno:  py -m pip install Pillow
"""

import json
import math
import pathlib
import sys

from PIL import Image, ImageChops, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
FOLDER = ROOT / "supabase" / "slike"
sys.path.insert(0, str(ROOT / "tool"))

SIZE = 256
# Isti kvadrat za sve ikonice: obuhvata crtež i sjenku svake ikonice iz paketa.
CROP = (66, 58, 450, 442)
SCALE = 4  # crta se u četiri puta većoj slici, pa smanjuje, radi glatkih ivica

OUTLINE = (100, 100, 100)
CUP = (250, 249, 246)
CUP_LINE = (190, 190, 185)
SHADOW = (236, 235, 231)
GLASS_LINE = (165, 170, 175)

# Probne slike sa dijakritikom i artikal čiju ikonicu dobijaju.
ALIASES = {
    "ČAJ": "CAJ",
    "ĐUS": "DJUS",
    "TOČENO": "TOCENO",
    "LEDENI ČAJ": "LEDENI C",
    "TOPLA ČOKOLADA": "TOPLA C",
    "SARAJEVSKO": "SARAJ",
    "GRAŠEVINA": "GRASEVINA",
    "NES APARAT": "NES ALEG",
}

BEERS = ["HEINEKEN", "STELLA", "BECKS", "CORONA", "RADLER", "BAVARIA", "SARAJ", "SOMERSBY"]


class Canvas:
    """Crtanje u koordinatama ikonice iz paketa (512 x 512)."""

    def __init__(self, zoom=1.0, ground=362):
        # Uvećanje oko dna crteža, za artikle koji su u stvarnosti manji (šolja kafe).
        self.zoom = zoom
        self.ground = ground
        self.image = Image.new("RGB", (512 * SCALE, 512 * SCALE), "white")
        self.draw = ImageDraw.Draw(self.image)

    def _xy(self, x, y):
        z = self.zoom
        return ((256 + (x - 256) * z) * SCALE, (self.ground + (y - self.ground) * z) * SCALE)

    def _p(self, points):
        return [self._xy(x, y) for x, y in points]

    def _box(self, box):
        x0, y0 = self._xy(box[0], box[1])
        x1, y1 = self._xy(box[2], box[3])
        return [x0, y0, x1, y1]

    def polygon(self, points, fill, outline=None, width=0):
        self.draw.polygon(self._p(points), fill=fill)
        if outline:
            pts = self._p(points)
            self.draw.line(pts + [pts[0]], fill=outline, width=round(width * SCALE * self.zoom), joint="curve")

    def rect(self, box, fill, outline=None, width=0, radius=0):
        self.draw.rounded_rectangle(
            self._box(box), radius=radius * SCALE * self.zoom, fill=fill,
            outline=outline, width=round(width * SCALE * self.zoom))

    def ellipse(self, box, fill, outline=None, width=0):
        self.draw.ellipse(self._box(box), fill=fill, outline=outline,
                          width=round(width * SCALE * self.zoom))

    def arc(self, box, start, end, fill, width):
        self.draw.arc(self._box(box), start, end, fill=fill,
                      width=round(width * SCALE * self.zoom))

    def line(self, points, fill, width):
        self.draw.line(self._p(points), fill=fill, width=round(width * SCALE * self.zoom))

    def shadow(self, box=(115, 380, 397, 430)):
        """Sjenka je ista kao u paketu, bez uvećanja."""
        self.draw.ellipse([v * SCALE for v in box], fill=SHADOW)

    def result(self):
        return self.image.resize((512, 512), Image.LANCZOS)


def profile(top, bottom, half_width, cx=256, steps=40):
    """Obris posude: half_width(t) za t od 0 (vrh) do 1 (dno)."""
    left, right = [], []
    for i in range(steps + 1):
        t = i / steps
        y = top + (bottom - top) * t
        w = half_width(t)
        left.append((cx - w, y))
        right.append((cx + w, y))
    return left + right[::-1]


def espresso():
    c = Canvas(zoom=1.45)
    c.shadow()
    c.ellipse((140, 322, 372, 362), CUP, CUP_LINE, 4)
    c.ellipse((176, 330, 336, 352), (240, 239, 235))
    c.arc((300, 250, 356, 310), -80, 80, CUP_LINE, 10)
    body = profile(236, 340, lambda t: 70 - 24 * t ** 2)
    c.polygon(body, CUP, CUP_LINE, 4)
    c.ellipse((186, 222, 326, 250), CUP, CUP_LINE, 4)
    c.ellipse((196, 228, 316, 245), (112, 68, 40))
    c.ellipse((214, 231, 298, 242), (168, 112, 64))
    return c.result()


def cappuccino():
    c = Canvas(zoom=1.25, ground=366)
    c.shadow()
    c.ellipse((120, 326, 392, 366), CUP, CUP_LINE, 4)
    c.ellipse((160, 334, 352, 356), (240, 239, 235))
    c.arc((318, 230, 380, 300), -80, 80, CUP_LINE, 11)
    body = profile(214, 342, lambda t: 92 - 30 * t ** 2)
    c.polygon(body, CUP, CUP_LINE, 4)
    c.ellipse((162, 196, 350, 232), CUP, CUP_LINE, 4)
    c.ellipse((172, 201, 340, 227), (226, 196, 160))
    c.ellipse((196, 205, 316, 223), (246, 236, 220))
    # Srce od pjene, kao na kapućinu.
    c.ellipse((240, 208, 258, 218), (226, 196, 160))
    c.ellipse((254, 208, 272, 218), (226, 196, 160))
    c.polygon([(241, 214), (271, 214), (256, 221)], (226, 196, 160))
    return c.result()


def draught_beer():
    c = Canvas()
    c.shadow()
    c.rect((282, 180, 346, 316), None, GLASS_LINE, 13, 26)
    c.rect((180, 150, 304, 372), (246, 248, 250), GLASS_LINE, 4, 12)
    c.rect((186, 172, 298, 366), (232, 160, 40), radius=9)
    for x in (214, 242, 270):
        c.line([(x, 196), (x, 346)], (244, 196, 104), 7)
    foam = (253, 250, 240)
    for cx, cy, r in ((196, 160, 22), (224, 146, 26), (256, 150, 24), (286, 158, 22)):
        c.ellipse((cx - r, cy - r, cx + r, cy + r), foam, CUP_LINE, 3)
    c.rect((178, 158, 306, 186), foam, radius=10)
    c.line([(181, 186), (303, 186)], CUP_LINE, 3)
    for cx, cy, r in ((196, 160, 22), (224, 146, 26), (256, 150, 24), (286, 158, 22)):
        c.ellipse((cx - r + 3, cy - r + 3, cx + r - 3, cy + r - 3), foam)
    return c.result()


def wine(liquid):
    c = Canvas()
    c.shadow((150, 384, 362, 424))
    c.ellipse((198, 368, 314, 392), (246, 248, 250), GLASS_LINE, 4)
    c.rect((250, 250, 262, 380), (246, 248, 250), GLASS_LINE, 3)
    bowl = profile(96, 262, lambda t: 64 * math.sqrt(max(0.0, 1 - t ** 2.4)))
    c.polygon(bowl, (246, 248, 250), GLASS_LINE, 4)
    level = profile(176, 258, lambda t: 64 * math.sqrt(max(0.0, 1 - (0.48 + 0.52 * t) ** 2.4)) - 4)
    c.polygon(level, liquid)
    c.ellipse((198, 168, 314, 184), liquid)
    c.line([(214, 116), (210, 160)], (255, 255, 255), 6)
    return c.result()


def ice_cream_stick():
    c = Canvas()
    c.shadow()
    c.rect((240, 296, 272, 386), (226, 188, 138), (184, 144, 98), 3, 10)
    c.rect((192, 110, 320, 326), (104, 64, 44), (78, 48, 32), 3, 52)
    # Odgrizen ugao.
    for cx, cy, r in ((318, 128, 22), (296, 112, 16)):
        c.ellipse((cx - r, cy - r, cx + r, cy + r), "white")
    c.rect((216, 150, 224, 290), (150, 102, 72), radius=4)
    return c.result()


def beer_bottle(body, label):
    c = Canvas()
    c.shadow()
    shape = [(240, 92), (272, 92), (272, 160), (306, 226), (306, 360), (298, 368),
             (214, 368), (206, 360), (206, 226), (240, 160)]
    c.polygon(shape, body, OUTLINE, 3)
    c.rect((236, 76, 276, 96), label, OUTLINE, 3, 4)
    c.rect((240, 128, 272, 148), label)
    c.rect((216, 252, 296, 316), label, "white", 3, 8)
    c.rect((214, 234, 220, 348), "white")
    return c.result()


def redrawn(source):
    """Ponovo nacrtane ikonice, po nazivu artikla."""
    def colors(name):
        im = source[name]
        return im.getpixel((310, 340)), im.getpixel((290, 272))

    icons = {
        "KAFA": espresso(),
        "KAPUCINO": cappuccino(),
        "TOCENO": draught_beer(),
        "KING": ice_cream_stick(),
        "GRASEVINA": wine((236, 214, 118)),
        "VRANAC": wine((122, 26, 44)),
    }
    for name in BEERS:
        icons[name] = beer_bottle(*colors(name))
    return icons


def finish(image):
    return image.convert("RGB").crop(CROP).resize((SIZE, SIZE), Image.LANCZOS)


def drop_credits(names):
    """Fotografije zamijenjene ikonicom više ne trebaju navod autora (tool/skini_slike.py)."""
    sources_path = FOLDER / "izvori.json"
    credits_path = FOLDER / "IZVORI.md"
    if not sources_path.exists():
        return
    sources = json.loads(sources_path.read_text(encoding="utf-8"))
    sources = {k: v for k, v in sources.items() if k not in names}
    if sources:
        sources_path.write_text(json.dumps(sources, ensure_ascii=False, indent=2) + "\n",
                                encoding="utf-8", newline="\n")
        lines = credits_path.read_text(encoding="utf-8").splitlines()
        kept = [line for line in lines
                if not line.startswith("| ") or line.startswith("| Slika")
                or line.split("|")[1].strip() in sources]
        credits_path.write_text("\n".join(kept) + "\n", encoding="utf-8", newline="\n")
    else:
        sources_path.unlink()
        credits_path.unlink(missing_ok=True)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    package = pathlib.Path(sys.argv[1])
    manifest = json.loads((package / "manifest.json").read_text(encoding="utf-8"))
    source = {}
    for entry in manifest:
        path = package / entry["image"]
        if not path.is_file():
            raise SystemExit(f"Nema slike {path} za {entry['name']}")
        source[entry["name"].strip().upper()] = Image.open(path).convert("RGB")

    icons = {name: finish(im) for name, im in source.items()}
    for name, im in redrawn(source).items():
        icons[name] = finish(im)
    for alias, name in ALIASES.items():
        icons[alias] = icons[name]

    for name, im in sorted(icons.items()):
        for old in FOLDER.glob(f"{name}.*"):
            if old.suffix.lower() in (".jpg", ".jpeg", ".png", ".webp"):
                old.unlink()
        im.quantize(colors=128, method=Image.Quantize.MEDIANCUT).save(
            FOLDER / f"{name}.png", optimize=True)
    print(f"{len(icons)} ikonica -> {FOLDER}")
    drop_credits(icons)

    import slike_u_sql
    slike_u_sql.main()


if __name__ == "__main__":
    main()
